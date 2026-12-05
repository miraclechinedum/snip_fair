import 'package:flutter_test/flutter_test.dart';
import 'package:snip_fair/features/safety/cubit/safety_report_form_cubit.dart';
import 'package:snip_fair/features/safety/data/evidence_rules.dart';
import 'package:snip_fair/features/safety/data/safety_models.dart';

import 'safety_fakes.dart';

EvidenceCandidate file(String name, {int mb = 1}) =>
    EvidenceCandidate(path: '/tmp/$name', sizeBytes: mb * 1024 * 1024);

void main() {
  group('evidence limits', () {
    test('accepts jpg/png/webp/pdf up to 10 MB', () {
      final selection = mergeEvidence(const [], [
        file('a.jpg'),
        file('b.PNG'),
        file('c.webp'),
        file('d.pdf', mb: 10),
      ]);
      expect(selection.accepted, hasLength(4));
      expect(selection.rejections, isEmpty);
    });

    test('rejects other types, oversized and empty files', () {
      final selection = mergeEvidence(const [], [
        file('clip.mov'),
        file('photo.heic'),
        file('big.jpg', mb: 11),
        const EvidenceCandidate(path: '/tmp/empty.png', sizeBytes: 0),
      ]);
      expect(selection.accepted, isEmpty);
      expect(selection.rejections, hasLength(4));
      expect(selection.rejections[2], contains('10 MB'));
    });

    test('never more than 5 files; duplicates ignored', () {
      final first = mergeEvidence(const [], [
        for (var i = 0; i < 4; i++) file('$i.jpg'),
      ]);
      final second = mergeEvidence(first.accepted, [
        file('0.jpg'),
        file('5.jpg'),
        file('6.jpg'),
      ]);
      expect(second.accepted, hasLength(EvidenceRules.maxFiles));
      expect(second.rejections.single, contains('up to 5'));
    });
  });

  group('report form', () {
    late FakeSafetyRepository repo;

    setUp(() => repo = FakeSafetyRepository());

    test('category and a real description are required', () async {
      final cubit = SafetyReportFormCubit(repo);
      expect(await cubit.submit(), isFalse);
      expect(cubit.state.categoryError, isNotNull);
      expect(cubit.state.descriptionError, isNotNull);
      expect(repo.callsNamed('report'), isEmpty);

      cubit
        ..selectCategory(SafetyReportCategory.harassment)
        ..setDescription('short');
      expect(await cubit.submit(), isFalse);
      expect(cubit.state.descriptionError, contains('at least'));

      cubit.setDescription('x' * 5001);
      expect(await cubit.submit(), isFalse);
      expect(cubit.state.descriptionError, contains('5000'));
      await cubit.close();
    });

    test('submits the draft with appointment, user and evidence', () async {
      final cubit = SafetyReportFormCubit(
        repo,
        appointmentId: '42',
        reportedUserId: '77',
      )
        ..selectCategory(SafetyReportCategory.unsafeLocation)
        ..setDescription('The address felt unsafe when I arrived.')
        ..addEvidence([file('a.jpg'), file('b.pdf')]);
      expect(await cubit.submit(), isTrue);

      final draft =
          repo.callsNamed('report').single.args['draft']! as SafetyReportDraft;
      expect(draft.category.apiValue, 'unsafe_location');
      expect(draft.appointmentId, '42');
      expect(draft.reportedUserId, '77');
      expect(draft.evidencePaths, ['/tmp/a.jpg', '/tmp/b.pdf']);
      expect(cubit.state.created?.reference, 'SC-2002');
      await cubit.close();
    });

    test('a failed submit keeps the form and says so', () async {
      repo.report = (_) => err(offlineFailure);
      final cubit = SafetyReportFormCubit(repo)
        ..selectCategory(SafetyReportCategory.other)
        ..setDescription('Something happened that worried me.');
      expect(await cubit.submit(), isFalse);
      expect(cubit.state.submitError, isNotNull);
      expect(cubit.state.created, isNull);
      expect(cubit.state.description, isNotEmpty);
      await cubit.close();
    });
  });
}
