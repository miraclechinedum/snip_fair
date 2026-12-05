import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:injectable/injectable.dart';
import 'package:snip_fair/core/di/injector.dart';

/// What part of the app's server data went stale.
enum RefreshKind {
  /// Appointment lists (customer or stylist). [RefreshTopic.id] optionally
  /// names the appointment that changed.
  appointments,

  /// One appointment's detail screen. [RefreshTopic.id] is required.
  appointmentDetail,
  wallet,
  earnings,
  dashboard,
  notifications,
  conversations,

  /// One chat thread's messages. [RefreshTopic.id] is the conversation id.
  chatMessages,

  /// Payment requests. [RefreshTopic.id] optionally names the request.
  paymentRequests,
  profile,

  /// Safety state (check-ins, cases). [RefreshTopic.id] optionally names
  /// the appointment.
  safety,

  /// The user's disputes (filed, under review, resolved).
  disputes,
}

/// A typed "please refetch" signal published on the [AppRefreshBus].
@immutable
class RefreshTopic {
  const RefreshTopic._(this.kind, [this.id]);

  const RefreshTopic.appointments([String? appointmentId])
      : this._(RefreshKind.appointments, appointmentId);
  const RefreshTopic.appointmentDetail(String appointmentId)
      : this._(RefreshKind.appointmentDetail, appointmentId);
  const RefreshTopic.wallet() : this._(RefreshKind.wallet);
  const RefreshTopic.earnings() : this._(RefreshKind.earnings);
  const RefreshTopic.dashboard() : this._(RefreshKind.dashboard);
  const RefreshTopic.notifications() : this._(RefreshKind.notifications);
  const RefreshTopic.conversations() : this._(RefreshKind.conversations);
  const RefreshTopic.chatMessages(String conversationId)
      : this._(RefreshKind.chatMessages, conversationId);

  /// Whichever chat thread is open (e.g. after a realtime reconnect).
  const RefreshTopic.activeChat() : this._(RefreshKind.chatMessages);
  const RefreshTopic.paymentRequests([String? paymentRequestId])
      : this._(RefreshKind.paymentRequests, paymentRequestId);
  const RefreshTopic.profile() : this._(RefreshKind.profile);
  const RefreshTopic.safety([String? appointmentId])
      : this._(RefreshKind.safety, appointmentId);
  const RefreshTopic.disputes() : this._(RefreshKind.disputes);

  final RefreshKind kind;

  /// The entity the topic is about, when it is about one.
  final String? id;

  /// True when this topic concerns appointment [appointmentId]: its detail,
  /// the list entry for it, or its safety state.
  bool concernsAppointment(String? appointmentId) {
    if (appointmentId == null || appointmentId.isEmpty) return false;
    return (kind == RefreshKind.appointmentDetail ||
            kind == RefreshKind.appointments ||
            kind == RefreshKind.safety) &&
        id == appointmentId;
  }

  @override
  bool operator ==(Object other) =>
      other is RefreshTopic && other.kind == kind && other.id == id;

  @override
  int get hashCode => Object.hash(kind, id);

  @override
  String toString() => id == null
      ? 'RefreshTopic(${kind.name})'
      : 'RefreshTopic(${kind.name}, $id)';
}

/// App-wide broadcast of [RefreshTopic]s.
///
/// The live cubits (the ones provided in `App` and route-scoped ones) listen
/// in their constructor and cancel in `close()`. Producers — the push
/// handler, app resume, login, post-action code — publish topics instead of
/// reaching for `getIt<SomeCubit>()`, which would build a throwaway instance
/// (every cubit is registered as a factory).
@LazySingleton()
class AppRefreshBus {
  final _controller = StreamController<RefreshTopic>.broadcast();

  Stream<RefreshTopic> get stream => _controller.stream;

  /// Topics of the given [kinds] only.
  Stream<RefreshTopic> on(Set<RefreshKind> kinds) =>
      stream.where((topic) => kinds.contains(topic.kind));

  void publish(RefreshTopic topic) {
    if (_controller.isClosed) return;
    _controller.add(topic);
  }

  void publishAll(Iterable<RefreshTopic> topics) {
    // Duplicate topics in one batch cause duplicate fetches.
    topics.toSet().forEach(publish);
  }

  @disposeMethod
  Future<void> dispose() => _controller.close();
}

/// The registered bus, or null (e.g. in unit tests that never set DI up).
AppRefreshBus? get registeredRefreshBus =>
    getIt.isRegistered<AppRefreshBus>() ? getIt<AppRefreshBus>() : null;

/// Publishes [topics] on the registered bus; a no-op without one.
void publishRefresh(Iterable<RefreshTopic> topics) =>
    registeredRefreshBus?.publishAll(topics);

/// Remembers when each key was last refreshed and answers whether it is due.
///
/// Used to throttle resume refreshes (30 s) and tab-switch refreshes (60 s).
class RefreshThrottle {
  RefreshThrottle({DateTime Function()? clock})
      : _clock = clock ?? DateTime.now;

  final DateTime Function() _clock;
  final Map<Object, DateTime> _last = {};

  /// True (and records "now") when [key] was never refreshed or the last
  /// refresh is at least [minInterval] old; false otherwise.
  bool tryAcquire(Object key, Duration minInterval) {
    final now = _clock();
    final last = _last[key];
    if (last != null && now.difference(last) < minInterval) return false;
    _last[key] = now;
    return true;
  }

  /// Records a refresh of [key] that happened for another reason.
  void markFresh(Object key) => _last[key] = _clock();

  void reset() => _last.clear();
}

/// Runs a refresh once for a burst of requests and never concurrently.
///
/// One push usually publishes several related topics (e.g. `appointments`
/// and `appointmentDetail(42)`); a cubit that refetches its list for each
/// would issue duplicate requests. Requests made in the same event-loop turn
/// share one run, and a request during a run queues exactly one more.
class CoalescedRefresh {
  CoalescedRefresh(this._task);

  final Future<void> Function() _task;
  bool _scheduled = false;
  bool _running = false;
  bool _pending = false;
  bool _disposed = false;

  void request() {
    if (_disposed) return;
    if (_running) {
      _pending = true;
      return;
    }
    if (_scheduled) return;
    _scheduled = true;
    Timer.run(_run);
  }

  Future<void> _run() async {
    _scheduled = false;
    if (_disposed) return;
    _running = true;
    try {
      await _task();
    } catch (_) {
      // A failed refresh leaves the previous data; the next topic retries.
    } finally {
      _running = false;
    }
    if (_pending) {
      _pending = false;
      request();
    }
  }

  void dispose() => _disposed = true;
}
