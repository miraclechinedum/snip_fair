import 'package:flutter_test/flutter_test.dart';
import 'package:snip_fair/features/safety/data/safety_copy.dart';
import 'package:snip_fair/features/safety/data/safety_models.dart';

void main() {
  /// Every fixed sentence shown in the safety UI.
  final allCopy = <String>[
    SafetyCopy.sheetTitle,
    SafetyCopy.safetyButtonLabel,
    SafetyCopy.safetyButtonSemantics,
    SafetyCopy.emergencyHeading,
    SafetyCopy.reportToSnipfairTitle,
    SafetyCopy.reportToSnipfairSubtitle,
    SafetyCopy.reportToSnipfairHint,
    SafetyCopy.shareDetailsTitle,
    SafetyCopy.shareDetailsSubtitle,
    SafetyCopy.defaultDisclaimer,
    SafetyCopy.helpConfirmation('SC-1'),
    SafetyCopy.helpConfirmation(null),
    SafetyCopy.helpFailed,
    SafetyCopy.reportConfirmation('SC-2'),
    SafetyCopy.checkinTitle,
    SafetyCopy.checkinAlreadyAnswered,
    SafetyCopy.checkinFailed,
    SafetyCopy.locationBackgroundNote,
    SafetyCopy.locationConsent('Thandi'),
    SafetyCopy.locationStale,
    SafetyCopy.blockedChatMessage,
    SafetyCopy.blockExplanation('Thandi'),
  ];

  group('safety wording', () {
    test('the help confirmation is the honest contract wording', () {
      expect(
        SafetyCopy.helpConfirmation('SC-9F3K'),
        'Your report has been sent to Snipfair (reference SC-9F3K). Our team '
        'will review it. Snipfair is not an emergency service — if you are in '
        'danger, call 10111 or 112.',
      );
    });

    test('no copy implies dispatch, help on the way or live monitoring', () {
      for (final text in allCopy) {
        final lower = text.toLowerCase();
        for (final phrase in [
          'dispatched',
          'on the way',
          'on its way',
          'help is coming',
          'monitoring',
          'monitored',
          'emergency services have been',
        ]) {
          expect(lower, isNot(contains(phrase)), reason: text);
        }
        expect(
          SafetyCopy.violatesPolicy(text, monitoringStaffed: false),
          isFalse,
          reason: text,
        );
      }
    });

    test('an API disclaimer that implies monitoring is replaced', () {
      const unsafe = EmergencyInfo(
        numbers: [],
        disclaimer: 'Our team is monitoring your appointment.',
      );
      expect(SafetyCopy.disclaimerFor(unsafe), SafetyCopy.defaultDisclaimer);

      const dispatch = EmergencyInfo(
        numbers: [],
        disclaimer: 'Help has been dispatched.',
        monitoringStaffed: true,
      );
      expect(SafetyCopy.disclaimerFor(dispatch), SafetyCopy.defaultDisclaimer);
    });

    test('a safe API disclaimer is shown as is; none falls back', () {
      const info = EmergencyInfo(
        numbers: [],
        disclaimer: 'Snipfair is not an emergency service.',
      );
      expect(
        SafetyCopy.disclaimerFor(info),
        'Snipfair is not an emergency service.',
      );
      expect(
        SafetyCopy.disclaimerFor(EmergencyInfo.fallback),
        SafetyCopy.defaultDisclaimer,
      );
    });

    test('built-in numbers are SAPS 10111, 112 and 10177', () {
      expect(
        EmergencyInfo.fallback.numbers.map((n) => n.number),
        ['10111', '112', '10177'],
      );
    });
  });

  group('share message', () {
    test('a fixed sentence and the link — nothing else', () {
      const url =
          'https://snipfair.test/s/AbCdEfGhIjKlMnOpQrStUvWxYz0123456789-_AbCdE';
      final message = SafetyCopy.shareMessage(url);
      expect(
        message,
        "I'm sharing my Snipfair appointment with you. You can view the "
        'appointment details here: $url',
      );
      expect(message, isNot(contains('@')));
      expect(message.toLowerCase(), isNot(contains('code')));
      expect(message.toLowerCase(), isNot(contains('address')));
    });
  });

  group('emergency info parsing', () {
    test('server numbers are sanitised; empty list falls back', () {
      final info = EmergencyInfo.fromJson(const {
        'data': {
          'numbers': [
            {'label': 'SAPS', 'number': '10 111'},
            {'label': 'Bad', 'number': 'call us'},
          ],
          'disclaimer': 'Not an emergency service.',
          'monitoring_staffed': false,
        },
      });
      expect(info.numbers.single.number, '10111');
      expect(info.monitoringStaffed, isFalse);

      final empty = EmergencyInfo.fromJson(const {
        'data': {'numbers': <Object>[]},
      });
      expect(empty.numbers, EmergencyInfo.fallback.numbers);
    });
  });
}
