import 'package:flutter_test/flutter_test.dart';
import 'package:snip_fair/core/services/app_refresh_bus.dart';
import 'package:snip_fair/core/services/push_contract.dart';

void main() {
  const notifications = RefreshTopic.notifications();
  const wallet = RefreshTopic.wallet();
  const earnings = RefreshTopic.earnings();

  group('topicsForPush', () {
    test('every push refreshes notifications, even an unknown type', () {
      expect(topicsForPush({'type': 'notification'}), {notifications});
      expect(topicsForPush({'type': 'something_new'}), {notifications});
      expect(topicsForPush({}), {notifications});
    });

    test('appointment: list + that appointment', () {
      expect(
        topicsForPush({
          'type': 'appointment',
          'type_identifier': '42',
          'event': 'appointment.approved',
        }),
        {
          notifications,
          const RefreshTopic.appointments('42'),
          const RefreshTopic.appointmentDetail('42'),
          // An accepted booking changes the dashboards' figures.
          const RefreshTopic.dashboard(),
        },
      );
    });

    for (final event in [
      'appointment.completed',
      'appointment.canceled',
      'appointment.rejected',
    ]) {
      test('appointment $event also refreshes wallet and earnings', () {
        final topics = topicsForPush({
          'type': 'appointment',
          'type_identifier': 7,
          'event': event,
        });
        expect(topics, containsAll([wallet, earnings]));
        expect(topics, contains(const RefreshTopic.appointmentDetail('7')));
      });
    }

    test('appointment.started does not touch money', () {
      final topics = topicsForPush({
        'type': 'appointment',
        'type_identifier': '7',
        'event': 'appointment.started',
      });
      expect(topics, isNot(contains(wallet)));
      expect(topics, isNot(contains(earnings)));
    });

    for (final type in ['chat', 'conversation', 'message']) {
      test('$type: conversations + that thread (legacy types too)', () {
        expect(
          topicsForPush({'type': type, 'type_identifier': '11'}),
          {
            notifications,
            const RefreshTopic.conversations(),
            const RefreshTopic.chatMessages('11'),
          },
        );
      });
    }

    test('payment_request: the request, money, and its thread', () {
      expect(
        topicsForPush({
          'type': 'payment_request',
          'type_identifier': '9',
          'conversation_id': '11',
          'event': 'payment_request.paid',
        }),
        {
          notifications,
          const RefreshTopic.paymentRequests('9'),
          wallet,
          earnings,
          const RefreshTopic.conversations(),
          const RefreshTopic.chatMessages('11'),
        },
      );
    });

    test('wallet: wallet and earnings', () {
      expect(
        topicsForPush({'type': 'wallet', 'event': 'earnings.released'}),
        {notifications, wallet, earnings},
      );
    });

    test('safety_checkin / safety_case: safety for the appointment', () {
      expect(
        topicsForPush({
          'type': 'safety_checkin',
          'type_identifier': 'c-1',
          'appointment_id': '42',
          'event': 'checkin.due',
        }),
        {
          notifications,
          const RefreshTopic.safety('42'),
          const RefreshTopic.appointmentDetail('42'),
        },
      );
      expect(
        topicsForPush({'type': 'safety_case', 'type_identifier': 'SC-1'}),
        {notifications, const RefreshTopic.safety()},
      );
    });

    test('safety_case with an appointment: reports list and appointment', () {
      expect(
        topicsForPush({
          'type': 'safety_case',
          'type_identifier': 'SC-1',
          'appointment_id': '42',
          'event': 'safety_case.updated',
        }),
        {
          notifications,
          const RefreshTopic.safety(),
          const RefreshTopic.safety('42'),
          const RefreshTopic.appointmentDetail('42'),
        },
      );
    });

    test('safety_checkin reminder refreshes the same appointment', () {
      final topics = topicsForPush({
        'type': 'safety_checkin',
        'type_identifier': 'c-2',
        'appointment_id': '42',
        'event': 'checkin.reminder',
      });
      expect(
        topics.where((t) => t.concernsAppointment('42')),
        hasLength(2),
      );
      expect(topics, isNot(contains(const RefreshTopic.safety())));
    });

    test('identity and stylist_approved refresh the profile', () {
      expect(
        topicsForPush({'type': 'identity', 'type_identifier': '5'}),
        {notifications, const RefreshTopic.profile()},
      );
      expect(
        topicsForPush({'type': 'stylist_approved'}),
        containsAll([notifications, const RefreshTopic.profile()]),
      );
    });

    test('dispute refreshes appointments', () {
      expect(
        topicsForPush({'type': 'dispute', 'type_identifier': '3'}),
        containsAll([notifications, const RefreshTopic.appointments()]),
      );
    });

    test('blank / "null" / "0" identifiers are ignored', () {
      for (final id in ['', 'null', '0', null]) {
        final topics = topicsForPush({'type': 'chat', 'type_identifier': id});
        expect(
          topics.where((t) => t.kind == RefreshKind.chatMessages),
          isEmpty,
        );
      }
    });
  });

  group('resolvePushDestination', () {
    for (final type in ['chat', 'conversation', 'message']) {
      test('$type opens the conversation', () {
        expect(
          resolvePushDestination({'type': type, 'type_identifier': '11'}),
          const PushDestination(PushDestinationKind.conversation, '11'),
        );
      });
    }

    test('chat without an id opens the list', () {
      expect(
        resolvePushDestination({'type': 'chat'}),
        const PushDestination(PushDestinationKind.conversationList),
      );
    });

    test('payment_request opens its conversation_id, not its own id', () {
      expect(
        resolvePushDestination({
          'type': 'payment_request',
          'type_identifier': '9',
          'conversation_id': '11',
        }),
        const PushDestination(PushDestinationKind.conversation, '11'),
      );
      expect(
        resolvePushDestination({
          'type': 'payment_request',
          'type_identifier': '9',
        }),
        const PushDestination(PushDestinationKind.conversationList),
      );
    });

    test('appointment, wallet, dispute, identity, approval, default', () {
      expect(
        resolvePushDestination({'type': 'appointment', 'type_identifier': 4}),
        const PushDestination(PushDestinationKind.appointment, '4'),
      );
      expect(
        resolvePushDestination({'type': 'wallet'}).kind,
        PushDestinationKind.wallet,
      );
      expect(
        resolvePushDestination({'type': 'dispute'}).kind,
        PushDestinationKind.dispute,
      );
      expect(
        resolvePushDestination({'type': 'identity'}).kind,
        PushDestinationKind.profile,
      );
      expect(
        resolvePushDestination({'type': 'stylist_approved'}).kind,
        PushDestinationKind.home,
      );
      expect(
        resolvePushDestination({'type': 'notification'}).kind,
        PushDestinationKind.notifications,
      );
      expect(
        resolvePushDestination({
          'type': 'safety_checkin',
          'appointment_id': '42',
        }),
        const PushDestination(PushDestinationKind.appointment, '42'),
      );
      expect(
        resolvePushDestination({'type': 'safety_checkin'}).kind,
        PushDestinationKind.notifications,
      );
      // A case update opens the report (type_identifier = reference).
      expect(
        resolvePushDestination({
          'type': 'safety_case',
          'type_identifier': 'SC-9F3K',
          'appointment_id': '42',
        }),
        const PushDestination(PushDestinationKind.safetyReport, 'SC-9F3K'),
      );
      expect(
        resolvePushDestination({'type': 'safety_case'}),
        const PushDestination(PushDestinationKind.safetyReports),
      );
    });
  });

  group('silent / display', () {
    test('silent "1", 1, true and "true" are silent', () {
      for (final value in ['1', 1, true, 'true']) {
        expect(isSilentPush({'silent': value}), isTrue, reason: '$value');
      }
      for (final value in ['0', 0, false, null, '']) {
        expect(isSilentPush({'silent': value}), isFalse, reason: '$value');
      }
    });

    test('a foreground push is shown only with something to show', () {
      expect(shouldDisplayForegroundPush({'title': 'Hi', 'body': 'x'}), isTrue);
      expect(shouldDisplayForegroundPush({'title': 'Hi'}), isTrue);
      expect(shouldDisplayForegroundPush({'title': ' ', 'body': ''}), isFalse);
      expect(shouldDisplayForegroundPush({'type': 'chat'}), isFalse);
      expect(
        shouldDisplayForegroundPush({'title': 'Hi', 'silent': '1'}),
        isFalse,
      );
    });
  });
}
