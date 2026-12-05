import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:snip_fair/features/safety/data/safety_copy.dart';

/// Acceptance guard (boundary 1): nothing the app can show — Dart string
/// literals in lib/, l10n ARB values, the iOS/Android platform strings —
/// claims that emergency services were dispatched / contacted / notified,
/// that help is on the way, or that anyone monitors the channel.
///
/// Scans source files, so new copy added anywhere in lib/ is covered.

/// Claims the app must never make.
final _forbidden = <RegExp>[
  RegExp(r'\bdispatch(ed|ing)\b', caseSensitive: false),
  RegExp(r'\bhelp is (on (the|its) way|coming)\b', caseSensitive: false),
  RegExp(r'\b(is|are|be) on (the|its|their) way\b', caseSensitive: false),
  RegExp(r'\bon its way\b', caseSensitive: false),
  RegExp(
    r'\b(emergency services|police|saps|ambulance|paramedics|authorities|'
    r'emergency contacts?)\b[^.]{0,40}?\b(have|has|were|was|are being|is being|'
    r'will be)\s+(been\s+)?(contacted|notified|alerted|called|informed|'
    r'dispatched|sent)\b',
    caseSensitive: false,
  ),
  RegExp(
    r"\bwe(\s+have|'ve|\s+will|'ll|\s+are)?\s+(contacted|notified|alerted|"
    r'called|calling|contacting|notifying|alerting)\s+(the\s+)?'
    '(police|saps|ambulance|emergency|authorities|paramedics)',
    caseSensitive: false,
  ),
  RegExp(r'\bmonitor(ed|ing|s)?\b', caseSensitive: false),
  RegExp(r'\b24/7\b', caseSensitive: false),
  RegExp(r'\blive support\b', caseSensitive: false),
  RegExp(r'\bin real time\b', caseSensitive: false),
  RegExp(r'\b(we are|someone is|we.re) watching\b', caseSensitive: false),
  RegExp(r'\btracking you\b', caseSensitive: false),
];

List<String> _violations(String text) => [
      for (final pattern in _forbidden)
        if (pattern.hasMatch(text)) pattern.firstMatch(text)!.group(0)!,
    ];

/// One literal: '...' or "..." on a single line (escapes allowed).
const _literal = r"""(?:r?'(?:[^'\\\n]|\\.)*'|r?"(?:[^"\\\n]|\\.)*")""";

/// Adjacent literals (Dart concatenates them) as one run.
final _literalRun = RegExp('$_literal(?:\\s*$_literal)*');
final _singleLiteral = RegExp(_literal);

/// Every user-visible-capable string in a Dart [source]: comments dropped,
/// adjacent literals joined (so 'help is ' 'on the way' is caught too).
List<String> dartStrings(String source) {
  final code = source
      .replaceAll(RegExp(r'/\*[\s\S]*?\*/'), '')
      .split('\n')
      .where((line) => !line.trimLeft().startsWith('//'))
      .join('\n');
  return [
    for (final run in _literalRun.allMatches(code))
      _singleLiteral
          .allMatches(run.group(0)!)
          .map((m) {
            final lit = m.group(0)!;
            final body = lit.startsWith('r') ? lit.substring(1) : lit;
            return body.substring(1, body.length - 1);
          })
          .join(),
  ];
}

/// safety_copy.dart legitimately lists the forbidden phrases themselves.
String _withoutPolicyLists(String source) => source.replaceAll(
      RegExp(
        r'static const (forbiddenPhrases|forbiddenWithoutMonitoring) = \[[\s\S]*?\];',
      ),
      '',
    );

void main() {
  group('guard self-test', () {
    test('catches the claims it is meant to catch', () {
      for (final bad in [
        'Help is on the way.',
        'Emergency services have been notified.',
        'The police were contacted.',
        "We've alerted the police.",
        'An officer has been dispatched',
        'Our team is monitoring your appointment',
        'This chat is monitored 24/7',
      ]) {
        expect(_violations(bad), isNotEmpty, reason: bad);
      }
      for (final ok in [
        SafetyCopy.defaultDisclaimer,
        SafetyCopy.helpConfirmation('SC-1'),
        'monitoring_staffed',
        'Call SAPS (Police), 10111',
      ]) {
        expect(_violations(ok), isEmpty, reason: ok);
      }
    });

    test('adjacent literals are joined and comments ignored', () {
      const source = '''
// Help is on the way (a comment, not shown)
final a = 'Help is '
    'on the way';
''';
      expect(dartStrings(source), ['Help is on the way']);
    });
  });

  test('no Dart string literal in lib/ makes a dispatch/monitoring claim', () {
    final files = Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where(
          (f) =>
              f.path.endsWith('.dart') &&
              !f.path.endsWith('.g.dart') &&
              !f.path.endsWith('.freezed.dart') &&
              !f.path.endsWith('.gr.dart') &&
              !f.path.endsWith('.config.dart'),
        )
        .toList();
    expect(files.length, greaterThan(100), reason: 'scan found lib/');

    final hits = <String>[];
    var scanned = 0;
    for (final file in files) {
      var source = file.readAsStringSync();
      if (file.path.endsWith('safety_copy.dart')) {
        source = _withoutPolicyLists(source);
      }
      for (final text in dartStrings(source)) {
        scanned++;
        final found = _violations(text);
        if (found.isNotEmpty) hits.add('${file.path}: "$text" → $found');
      }
    }
    expect(scanned, greaterThan(1000), reason: 'literals were extracted');
    expect(hits, isEmpty, reason: hits.join('\n'));
  });

  test('l10n ARB values make no such claim', () {
    final arbs = Directory('lib/l10n')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.arb'));
    expect(arbs, isNotEmpty);
    for (final arb in arbs) {
      final hits = _violations(arb.readAsStringSync());
      expect(hits, isEmpty, reason: arb.path);
    }
  });

  test('iOS / Android platform strings make no such claim', () {
    for (final path in [
      'ios/Runner/Info.plist',
      'android/app/src/main/res/values/strings.xml',
    ]) {
      final file = File(path);
      if (!file.existsSync()) continue;
      expect(_violations(file.readAsStringSync()), isEmpty, reason: path);
    }
  });

  test("SafetyCopy's own policy list still forbids the core claims", () {
    for (final phrase in [
      'dispatched',
      'on the way',
      'help is coming',
      'emergency services have been',
    ]) {
      expect(SafetyCopy.forbiddenPhrases, contains(phrase));
    }
    expect(SafetyCopy.forbiddenWithoutMonitoring, contains('monitored'));
  });
}
