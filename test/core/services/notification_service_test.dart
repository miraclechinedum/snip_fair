import 'package:flutter_test/flutter_test.dart';
import 'package:snip_fair/core/services/app_refresh_bus.dart';
import 'package:snip_fair/core/services/notification_service.dart';
import 'package:snip_fair/core/services/push_contract.dart';

void main() {
  late List<Map<String, Object?>> shown;
  late List<Set<RefreshTopic>> published;
  late NotificationService service;

  setUp(() {
    shown = [];
    published = [];
    service = NotificationService.forTesting(
      display: ({required id, title, body, payload}) async {
        shown.add({'id': id, 'title': title, 'body': body, 'payload': payload});
      },
      publishTopics: (topics) => published.add(topics.toSet()),
    );
  });

  group('foreground pushes', () {
    test('a silent push is never displayed but still refreshes', () async {
      final displayed = await service.handleForegroundMessage(
        {'type': 'appointment', 'type_identifier': '4', 'silent': '1'},
        messageId: 'm1',
      );

      expect(displayed, isFalse);
      expect(shown, isEmpty);
      expect(
        published.single,
        contains(const RefreshTopic.appointmentDetail('4')),
      );
    });

    test('a data-only push with no title or body is not displayed', () async {
      final displayed = await service.handleForegroundMessage(
        {'type': 'chat', 'type_identifier': '11', 'title': null, 'body': ''},
        messageId: 'm2',
      );

      expect(displayed, isFalse);
      expect(shown, isEmpty);
      expect(published.single, contains(const RefreshTopic.chatMessages('11')));
    });

    test('a visible push is displayed once, with its message id', () async {
      final displayed = await service.handleForegroundMessage(
        {'type': 'chat', 'type_identifier': '11', 'title': 'Ada', 'body': 'hi'},
        messageId: 'm3',
      );

      expect(displayed, isTrue);
      expect(shown.single['title'], 'Ada');
      expect(
        shown.single['payload']! as String,
        contains(NotificationService.messageIdKey),
      );
    });

    test('the same message id is processed only once', () async {
      final data = {'type': 'chat', 'type_identifier': '11', 'title': 'Ada'};
      await service.handleForegroundMessage(data, messageId: 'dup');
      await service.handleForegroundMessage(data, messageId: 'dup');

      expect(shown, hasLength(1));
      expect(published, hasLength(1));
    });
  });

  group('taps', () {
    test('tapping a shown foreground notification is not delivered twice',
        () async {
      final updates = <Map<String, dynamic>>[];
      final sub = service.updates.listen(updates.add);
      addTearDown(sub.cancel);
      final taps = <Map<String, dynamic>>[];
      service.setTapHandler((data) {
        taps.add(data);
        return true;
      });

      await service.handleForegroundMessage(
        {'type': 'chat', 'type_identifier': '11', 'title': 'Ada'},
        messageId: 'm4',
      );
      service.handleLocalNotificationTap(shown.single['payload']! as String);
      await pumpEventQueue();

      expect(updates, hasLength(1));
      expect(published, hasLength(1));
      expect(taps, hasLength(1));
      expect(taps.single['type_identifier'], '11');
      expect(
        taps.single.containsKey(NotificationService.messageIdKey),
        isFalse,
      );
    });

    test('a cold-start tap is buffered and replayed once a handler exists', () {
      service.handleOpenedMessage(
        {'type': 'appointment', 'type_identifier': '4'},
        messageId: 'cold',
      );
      expect(service.pendingTap, isNotNull);

      final taps = <Map<String, dynamic>>[];
      service.setTapHandler((data) {
        taps.add(data);
        return true;
      });

      expect(taps.single['type_identifier'], '4');
      expect(service.pendingTap, isNull);
    });

    test('a tap stays pending until the session is authenticated', () {
      var authenticated = false;
      final taps = <Map<String, dynamic>>[];
      bool handler(Map<String, dynamic> data) {
        if (!authenticated) return false;
        taps.add(data);
        return true;
      }

      service
        ..setTapHandler(handler)
        ..handleOpenedMessage({'type': 'chat', 'type_identifier': '11'});
      expect(taps, isEmpty);
      expect(service.pendingTap, isNotNull);

      authenticated = true;
      service.replayPendingTap();

      expect(taps, hasLength(1));
      expect(service.pendingTap, isNull);
    });

    test('a cleared handler no longer receives taps', () {
      final taps = <Map<String, dynamic>>[];
      bool handler(Map<String, dynamic> data) {
        taps.add(data);
        return true;
      }

      service
        ..setTapHandler(handler)
        ..clearTapHandler(handler)
        ..handleOpenedMessage({'type': 'chat', 'type_identifier': '11'});

      expect(taps, isEmpty);
      expect(service.pendingTap, isNotNull);
    });

    test('silent pushes never navigate', () {
      final taps = <Map<String, dynamic>>[];
      service
        ..setTapHandler((data) {
          taps.add(data);
          return true;
        })
        ..handleOpenedMessage({'type': 'chat', 'silent': '1'});

      expect(taps, isEmpty);
      expect(service.pendingTap, isNull);
    });
  });

  group('in-app presentation and realtime de-duplication', () {
    test('a push the open screen presents itself gets no system banner',
        () async {
      service.presentsInApp = (data) => data['type'] == 'chat';

      final chat = await service.handleForegroundMessage(
        {'type': 'chat', 'type_identifier': '5', 'title': 'New message'},
        messageId: 'm-chat',
      );
      final wallet = await service.handleForegroundMessage(
        {'type': 'wallet', 'title': 'Wallet credited'},
        messageId: 'm-wallet',
      );

      expect(chat, isFalse);
      expect(wallet, isTrue);
      expect(shown.map((n) => n['title']), ['Wallet credited']);
      expect(published, hasLength(2), reason: 'both still refresh');
    });

    test('a change already applied from realtime does not refresh again',
        () async {
      const changeId = 'change-already-seen';
      SeenChanges.shared.firstTime(changeId);

      await service.handleForegroundMessage(
        {
          'type': 'appointment',
          'type_identifier': '4',
          'change_id': changeId,
          'title': 'Booking approved',
        },
        messageId: 'm-seen',
      );
      await service.handleForegroundMessage(
        {
          'type': 'appointment',
          'type_identifier': '4',
          'change_id': 'change-new',
          'title': 'Booking approved',
        },
        messageId: 'm-new',
      );

      expect(published, hasLength(1), reason: 'only the new change refreshes');
      expect(shown, hasLength(2), reason: 'the banner is not de-duplicated');
    });
  });
}
