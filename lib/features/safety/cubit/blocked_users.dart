import 'dart:async';

import 'package:bloc/bloc.dart';
import 'package:injectable/injectable.dart';
import 'package:snip_fair/core/errors/exception/remote_exception.dart';
import 'package:snip_fair/core/network/api_result.dart';
import 'package:snip_fair/core/services/app_refresh_bus.dart';
import 'package:snip_fair/core/services/session_status_holder.dart';
import 'package:snip_fair/core/utils/base/process_state.dart';
import 'package:snip_fair/features/safety/data/safety_models.dart';
import 'package:snip_fair/features/safety/data/safety_repository.dart';

class BlockActionResult {
  const BlockActionResult({required this.ok, this.message});

  final bool ok;
  final String? message;
}

/// The signed-in user's block list, shared by every Block/Unblock action so
/// menus can show the right one. Reloaded when the signed-in user changes.
@LazySingleton()
class BlockedUsersStore {
  BlockedUsersStore(
    this._repository, {
    @ignoreParam SessionStatusHolder? sessionStatus,
  }) : _sessionStatus = sessionStatus;

  final SafetyRepository _repository;
  final SessionStatusHolder? _sessionStatus;
  final _changes = StreamController<List<BlockedUser>>.broadcast();
  List<BlockedUser>? _users;
  String? _ownerId;
  Future<ApiResult<List<BlockedUser>>>? _inFlight;

  Stream<List<BlockedUser>> get changes => _changes.stream;

  String? get _currentUserId =>
      (_sessionStatus ?? registeredSessionStatus)?.userId;

  /// The list, when loaded for the current user.
  List<BlockedUser>? get users => _ownerId == _currentUserId ? _users : null;

  /// True/false once loaded; null when not known yet.
  bool? isBlocked(String userId) => users?.any((u) => u.userId == userId);

  Future<ApiResult<List<BlockedUser>>> load({bool force = false}) {
    final owner = _currentUserId;
    final cached = users;
    if (!force && cached != null) {
      return Future.value(ApiResult.success(data: cached));
    }
    final inFlight = _inFlight;
    if (inFlight != null) return inFlight;
    final request = _repository.getBlockedUsers().then((result) {
      result.when(
        success: (list) => _set(list, owner),
        failure: (_) {},
      );
      return result;
    }).whenComplete(() => _inFlight = null);
    _inFlight = request;
    return request;
  }

  void _set(List<BlockedUser> users, String? owner) {
    _users = List.unmodifiable(users);
    _ownerId = owner;
    if (!_changes.isClosed) _changes.add(_users!);
  }

  Future<BlockActionResult> block(
    String userId, {
    String? name,
    String? reason,
  }) async {
    final result = await _repository.blockUser(userId, reason: reason);
    return result.when(
      success: (_) {
        final current = users ?? const <BlockedUser>[];
        if (!current.any((u) => u.userId == userId)) {
          _set(
            [
              ...current,
              BlockedUser(
                userId: userId,
                name: name,
                createdAt: DateTime.now(),
              ),
            ],
            _currentUserId,
          );
        }
        unawaited(load(force: true));
        // Discovery and chats hide or refuse blocked users now.
        publishRefresh(const [RefreshTopic.conversations()]);
        return const BlockActionResult(ok: true);
      },
      failure: (error) => BlockActionResult(
        ok: false,
        message: remoteErrorMessage(
          error,
          fallback: "We couldn't block this user. Please try again.",
        ),
      ),
    );
  }

  Future<BlockActionResult> unblock(String userId) async {
    final result = await _repository.unblockUser(userId);
    return result.when(
      success: (_) {
        final current = users;
        if (current != null) {
          _set(
            current.where((u) => u.userId != userId).toList(),
            _currentUserId,
          );
        }
        unawaited(load(force: true));
        publishRefresh(const [RefreshTopic.conversations()]);
        return const BlockActionResult(ok: true);
      },
      failure: (error) => BlockActionResult(
        ok: false,
        message: remoteErrorMessage(
          error,
          fallback: "We couldn't unblock this user. Please try again.",
        ),
      ),
    );
  }

  @disposeMethod
  Future<void> dispose() => _changes.close();
}

/// The "Blocked users" screen.
class BlockedUsersCubit extends Cubit<ProcessState<List<BlockedUser>>> {
  BlockedUsersCubit(this._store) : super(const ProcessState.init(null)) {
    _sub = _store.changes.listen((users) {
      if (!isClosed) emit(ProcessState.success(users));
    });
  }

  final BlockedUsersStore _store;
  StreamSubscription<List<BlockedUser>>? _sub;

  Future<void> load() async {
    emit(ProcessState.loading(state.data));
    final result = await _store.load(force: true);
    if (isClosed) return;
    result.when(
      success: (users) => emit(ProcessState.success(users)),
      failure: (error) => emit(ProcessState.error(error, state.data)),
    );
  }

  Future<BlockActionResult> unblock(String userId) => _store.unblock(userId);

  @override
  Future<void> close() async {
    await _sub?.cancel();
    return super.close();
  }
}
