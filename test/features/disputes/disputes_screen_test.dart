import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:snip_fair/core/data/models/server_error.dart';
import 'package:snip_fair/core/data/repositories/profile_repository.dart';
import 'package:snip_fair/core/domain/entities/dispute_list/dispute.dart';
import 'package:snip_fair/core/domain/entities/dispute_list/dispute_list.dart';
import 'package:snip_fair/core/errors/exception/remote_exception.dart';
import 'package:snip_fair/core/network/api_result.dart';
import 'package:snip_fair/core/presentation/widgets/list_load_error.dart';
import 'package:snip_fair/core/services/app_refresh_bus.dart';
import 'package:snip_fair/features/disputes/cubit/disputes_cubit.dart';
import 'package:snip_fair/features/disputes/dispute_presentation.dart';
import 'package:snip_fair/features/disputes/views/disputes_screen.dart';

class _MockProfileRepository extends Mock implements ProfileRepository {}

/// One row of `GET /dispute/list`, as the backend presents it to a stylist
/// (viewer id 7): `customer` is the counterparty.
Map<String, dynamic> _disputeJson({
  required int id,
  String refId = 'DSP-0001',
  String status = 'open',
  String priority = 'medium',
  String comment = 'The stylist arrived two hours late.',
  String customerName = 'Thandi Mokoena',
  String service = 'Knotless braids',
  String createdAt = '2026-11-20T10:00:00Z',
  String customerId = '9',
  String stylistId = '7',
}) =>
    {
      'id': id,
      'ref_id': refId,
      'status': status,
      'priority': priority,
      'comment': comment,
      'image_urls': <String>[],
      'from': 'customer',
      'appointment_id': '42',
      'customer_id': customerId,
      'stylist_id': stylistId,
      'created_at': createdAt,
      'updated_at': createdAt,
      'appointment': {
        'id': 42,
        'booking_id': 'SNP-0042',
        'portfolio': {'id': 3, 'title': service},
      },
      'customer': {
        'id': int.parse(customerId),
        'name': customerName,
        'avatar': null,
        'role': 'customer',
      },
      'stylist': {
        'id': int.parse(stylistId),
        'name': 'Lerato Dube',
        'avatar': null,
        'role': 'stylist',
      },
      'messages': <Object>[],
    };

Dispute _dispute(Map<String, dynamic> json) => Dispute.fromJson(json);

ApiResult<DisputeList> _page(List<Dispute> rows, {String? next}) =>
    ApiResult.success(data: DisputeList(data: rows, nextCursor: next));

final _sample = [
  _dispute(_disputeJson(id: 1)),
  _dispute(
    _disputeJson(
      id: 2,
      refId: 'DSP-0002',
      status: 'in_progress',
      priority: 'high',
      comment: 'Service was not completed as booked.',
      customerName: 'Zanele Khumalo',
      service: 'Silk press',
      createdAt: '2026-11-25T08:00:00Z',
    ),
  ),
  _dispute(
    _disputeJson(
      id: 3,
      refId: 'DSP-0003',
      status: 'resolved',
      priority: 'low',
      comment: 'Refund requested for the cancelled appointment.',
      customerName: 'Ayanda Nkosi',
      service: 'Gel manicure',
      createdAt: '2026-12-01T12:00:00Z',
    ),
  ),
];

const _timeout = ApiResult<DisputeList>.failure(
  error: RemoteException.timeoutError(),
);

void main() {
  late _MockProfileRepository repo;

  setUp(() => repo = _MockProfileRepository());

  void stubPages(
    Future<ApiResult<DisputeList>> Function(String? cursor) answer,
  ) {
    when(
      () => repo.getDisputes(
        cursor: any(named: 'cursor'),
        perPage: any(named: 'perPage'),
      ),
    ).thenAnswer((inv) => answer(inv.namedArguments[#cursor] as String?));
  }

  DisputesCubit newCubit() {
    final cubit = DisputesCubit(repo, refreshBus: AppRefreshBus());
    addTearDown(cubit.close);
    return cubit;
  }

  group('DisputesCubit', () {
    test('loads every page so search and filters see all disputes', () async {
      final cursors = <String?>[];
      stubPages((cursor) async {
        cursors.add(cursor);
        return switch (cursor) {
          null => _page([_sample[0]], next: 'c2'),
          'c2' => _page([_sample[1]], next: 'c3'),
          _ => _page([_sample[2]]),
        };
      });
      final cubit = newCubit();
      await cubit.fetchDisputes();

      expect(cursors, [null, 'c2', 'c3']);
      expect(cubit.state.disputes.map((d) => d.id), [1, 2, 3]);
      expect(cubit.state.hasLoaded, isTrue);
      verify(
        () => repo.getDisputes(
          cursor: any(named: 'cursor'),
          perPage: DisputesCubit.pageSize,
        ),
      ).called(3);
    });

    test('a cursor that never ends stops at the page bound', () async {
      var n = 0;
      stubPages((_) async => _page([_sample[0]], next: 'c${++n}'));
      final cubit = newCubit();
      await cubit.fetchDisputes();
      expect(n, DisputesCubit.maxPages);
    });

    test('a failure shows the error and keeps nothing half-loaded', () async {
      stubPages(
        (cursor) async =>
            cursor == null ? _page([_sample[0]], next: 'c2') : _timeout,
      );
      final cubit = newCubit();
      await cubit.fetchDisputes();
      expect(cubit.state.disputes, isEmpty);
      expect(cubit.state.errorMessage, isNotNull);
      expect(cubit.state.isLoading, isFalse);
    });

    test('search and filters are kept in state and cleared together', () {
      final cubit = newCubit()
        ..search('braids')
        ..filterStatus('open')
        ..filterPriority('high');
      expect(cubit.state.hasFilters, isTrue);
      cubit.clearFilters();
      expect(cubit.state.query, '');
      expect(cubit.state.status, isNull);
      expect(cubit.state.priority, isNull);
      expect(cubit.state.hasFilters, isFalse);
    });
  });

  group('presentation helpers', () {
    test('labels', () {
      expect(disputeLabel('in_progress'), 'In Progress');
      expect(disputeLabel('risky'), 'Risky');
      expect(disputeLabel(null), 'Unknown');
    });

    test('the counterparty follows the viewer, as on the backend', () {
      final d = _sample[0];
      expect(disputeCounterparty(d, '7').role, 'Customer');
      expect(disputeCounterparty(d, '7').name, 'Thandi Mokoena');
      expect(disputeCounterparty(d, '9').role, 'Stylist');
      expect(disputeCounterparty(d, '9').name, 'Lerato Dube');
    });

    test('filtering matches reference, name, service and reason', () {
      List<int?> ids(String q, {String? status, String? priority}) =>
          filterDisputes(
            _sample,
            query: q,
            status: status,
            priority: priority,
            viewerId: '7',
          ).map((d) => d.id).toList();

      expect(ids(''), [1, 2, 3]);
      expect(ids('dsp-0002'), [2]);
      expect(ids('ayanda'), [3]);
      expect(ids('SILK'), [2]);
      expect(ids('two hours late'), [1]);
      expect(ids('', status: 'resolved'), [3]);
      expect(ids('', priority: 'high'), [2]);
      expect(ids('', status: 'open', priority: 'high'), isEmpty);
    });
  });

  group('Disputes screen', () {
    late List<Dispute> opened;

    Future<DisputesCubit> pumpScreen(
      WidgetTester tester, {
      double width = 390,
      bool fetch = true,
    }) async {
      opened = [];
      tester.view
        ..physicalSize = Size(width * 3, 2400 * 3)
        ..devicePixelRatio = 3.0;
      addTearDown(tester.view.reset);
      final cubit = newCubit();
      await tester.pumpWidget(
        ScreenUtilInit(
          designSize: const Size(390, 844),
          builder: (_, __) => MaterialApp(
            home: BlocProvider.value(
              value: cubit,
              child: DisputesView(
                viewerId: '7',
                onOpenDispute: (_, dispute) => opened.add(dispute),
              ),
            ),
          ),
        ),
      );
      if (fetch) unawaited(cubit.fetchDisputes());
      await tester.pump();
      return cubit;
    }

    testWidgets('loading: header and a spinner, no empty-state copy',
        (tester) async {
      final pending = Completer<ApiResult<DisputeList>>();
      stubPages((_) => pending.future);
      await pumpScreen(tester);

      expect(find.byKey(const Key('disputes-title')), findsOneWidget);
      expect(find.byKey(const Key('disputes-loading')), findsOneWidget);
      expect(find.text("You're all caught up!"), findsNothing);
      expect(find.byKey(const Key('disputes-total-count')), findsNothing);

      pending.complete(_page(_sample));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('disputes-loading')), findsNothing);
    });

    testWidgets('populated: header, count and every card field',
        (tester) async {
      stubPages((_) async => _page(_sample));
      await pumpScreen(tester);
      await tester.pumpAndSettle();

      expect(find.text('Disputes'), findsOneWidget);
      expect(
        find.text('Manage and track your appointment disputes.'),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('disputes-total-count')),
          matching: find.text('3'),
        ),
        findsOneWidget,
      );
      for (final id in [1, 2, 3]) {
        expect(find.byKey(Key('dispute-card-$id')), findsOneWidget);
      }

      String textOf(String key) => tester
          .widget<Text>(
            find.descendant(
              of: find.byKey(Key(key)),
              matching: find.byType(Text),
            ),
          )
          .data!;
      expect(textOf('dispute-ref-2'), 'DSP-0002');
      expect(textOf('dispute-party-2'), 'Zanele Khumalo');
      expect(textOf('dispute-service-2'), 'Silk press');
      expect(
        textOf('dispute-reason-2'),
        'Service was not completed as booked.',
      );
      expect(textOf('dispute-date-2'), startsWith('Submitted 25 Nov 2026'));
      expect(
        find.descendant(
          of: find.byKey(const Key('dispute-status-2')),
          matching: find.text('In Progress'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('dispute-priority-2')),
          matching: find.text('High priority'),
        ),
        findsOneWidget,
      );
      expect(find.text('Customer'), findsNWidgets(3));
    });

    testWidgets('"View Details" opens that dispute', (tester) async {
      stubPages((_) async => _page(_sample));
      await pumpScreen(tester);
      await tester.pumpAndSettle();

      final button = find.byKey(const Key('dispute-view-details-3'));
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pump();
      expect(opened.map((d) => d.id), [3]);
    });

    testWidgets('empty: the caught-up message, no filters', (tester) async {
      stubPages((_) async => _page(const []));
      await pumpScreen(tester);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('disputes-empty')), findsOneWidget);
      expect(find.text("You're all caught up!"), findsOneWidget);
      expect(
        find.text("You don't have any appointment disputes at the moment."),
        findsOneWidget,
      );
      expect(find.byKey(const Key('disputes-search')), findsNothing);
      expect(
        find.descendant(
          of: find.byKey(const Key('disputes-total-count')),
          matching: find.text('0'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('error: the message and a retry that loads the list',
        (tester) async {
      var calls = 0;
      stubPages((_) async {
        calls++;
        return calls == 1
            ? const ApiResult.failure(
                error: RemoteException.serverError(
                  500,
                  ServerError(message: 'Disputes are unavailable right now.'),
                ),
              )
            : _page(_sample);
      });
      await pumpScreen(tester);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('disputes-error')), findsOneWidget);
      expect(find.text('Disputes are unavailable right now.'), findsOneWidget);
      expect(find.text("You're all caught up!"), findsNothing);

      await tester.tap(find.byKey(const Key('disputes-retry')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('disputes-error')), findsNothing);
      expect(find.byKey(const Key('dispute-card-1')), findsOneWidget);
      expect(calls, 2);
    });

    testWidgets('search narrows the list; clearing restores it',
        (tester) async {
      stubPages((_) async => _page(_sample));
      await pumpScreen(tester);
      await tester.pumpAndSettle();

      await tester.enterText(find.byKey(const Key('disputes-search')), 'silk');
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('dispute-card-2')), findsOneWidget);
      expect(find.byKey(const Key('dispute-card-1')), findsNothing);
      expect(find.byKey(const Key('dispute-card-3')), findsNothing);
      expect(find.text('Showing 1 of 3'), findsOneWidget);

      await tester.enterText(find.byKey(const Key('disputes-search')), 'zzz');
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('disputes-no-matches')), findsOneWidget);

      await tester.tap(find.byKey(const Key('disputes-clear-filters')));
      await tester.pumpAndSettle();
      for (final id in [1, 2, 3]) {
        expect(find.byKey(Key('dispute-card-$id')), findsOneWidget);
      }
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('disputes-search')))
            .controller!
            .text,
        isEmpty,
      );
    });

    Future<void> pick(
      WidgetTester tester,
      String filterKey,
      String label,
    ) async {
      await tester.tap(find.byKey(Key(filterKey)));
      await tester.pumpAndSettle();
      await tester.tap(find.text(label).last);
      await tester.pumpAndSettle();
    }

    testWidgets('status and priority filters, then clear', (tester) async {
      stubPages((_) async => _page(_sample));
      await pumpScreen(tester);
      await tester.pumpAndSettle();

      await pick(tester, 'disputes-status-filter', 'Resolved');
      expect(find.byKey(const Key('dispute-card-3')), findsOneWidget);
      expect(find.byKey(const Key('dispute-card-1')), findsNothing);
      expect(find.byKey(const Key('dispute-card-2')), findsNothing);

      await pick(tester, 'disputes-status-filter', 'All statuses');
      await pick(tester, 'disputes-priority-filter', 'High');
      expect(find.byKey(const Key('dispute-card-2')), findsOneWidget);
      expect(find.byKey(const Key('dispute-card-1')), findsNothing);

      await pick(tester, 'disputes-status-filter', 'Open');
      expect(find.byKey(const Key('disputes-no-matches')), findsOneWidget);

      await tester.tap(find.byKey(const Key('disputes-clear-filters')));
      await tester.pumpAndSettle();
      for (final id in [1, 2, 3]) {
        expect(find.byKey(Key('dispute-card-$id')), findsOneWidget);
      }
      expect(find.byKey(const Key('disputes-clear-filters')), findsNothing);
    });

    testWidgets('a failed refresh keeps the list and shows a banner',
        (tester) async {
      var calls = 0;
      stubPages((_) async => ++calls == 1 ? _page(_sample) : _timeout);
      final cubit = await pumpScreen(tester);
      await tester.pumpAndSettle();

      await cubit.fetchDisputes();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('dispute-card-1')), findsOneWidget);
      expect(find.byType(ListRefreshFailedBanner), findsOneWidget);
      expect(find.byKey(const Key('disputes-error')), findsNothing);
    });

    for (final width in [320.0, 360.0, 390.0]) {
      testWidgets('no overflow at $width pt (long values)', (tester) async {
        stubPages(
          (_) async => _page([
            ..._sample,
            _dispute(
              _disputeJson(
                id: 4,
                refId: 'DSP-2026-12-0000000004-EXTRA-LONG-REFERENCE',
                status: 'in_progress',
                priority: 'risky',
                customerName:
                    'Nomvula Thandiwe Mokoena-Dlamini van der Merwe Jacobs',
                service: 'Knotless braids, waist length, with curls and a wash',
                comment: List.filled(20, 'The service was not done.').join(' '),
              ),
            ),
          ]),
        );
        await pumpScreen(tester, width: width);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        // The filters and the empty states fit too.
        await pick(tester, 'disputes-priority-filter', 'Risky');
        await pick(tester, 'disputes-status-filter', 'In Progress');
        expect(tester.takeException(), isNull);
        expect(find.byKey(const Key('dispute-card-4')), findsOneWidget);
      });

      testWidgets('empty and error states fit at $width pt', (tester) async {
        stubPages((_) async => _page(const []));
        final cubit = await pumpScreen(tester, width: width);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        stubPages((_) async => _timeout);
        await cubit.fetchDisputes();
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('disputes-error')), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  });
}
