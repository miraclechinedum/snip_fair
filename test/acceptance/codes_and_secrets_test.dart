import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:snip_fair/core/data/repositories/appointment_repository.dart';
import 'package:snip_fair/core/domain/entities/apointment/appointment.dart';
import 'package:snip_fair/core/domain/entities/appointment_lifecycle/appointment_lifecycle.dart';
import 'package:snip_fair/core/network/api_result.dart';
import 'package:snip_fair/core/network/redacting_log_interceptor.dart';
import 'package:snip_fair/core/services/app_refresh_bus.dart';
import 'package:snip_fair/features/appointments/lifecycle/cubit/appointment_lifecycle_cubit.dart';
import 'package:snip_fair/features/appointments/lifecycle/widgets/stylist_lifecycle_section.dart';

import '../helpers/appointment_fixtures.dart';

/// Boundary 6: one-time codes and secrets.
/// - The customer-side display of the meet-up code is proven in
///   test/features/appointments/lifecycle_widgets_test.dart
///   ("meet-up code: shown large, no copy, cleared on expiry").
/// - ?session_code= (not ?auth_token=) for web views is proven in
///   test/core/services/web_session_service_test.dart.

class _MockAppointmentRepository extends Mock
    implements AppointmentRepository {}

/// Answers every request locally with [body]; never a real host.
class _Adapter implements HttpClientAdapter {
  _Adapter(this.body);

  final Object body;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async =>
      ResponseBody.fromString(
        jsonEncode(body),
        200,
        headers: {
          Headers.contentTypeHeader: ['application/json'],
        },
      );

  @override
  void close({bool force = false}) {}
}

const _shareToken = 'Zk3vQ9xT2mLp8RbW4nYc7HsJ1dFgA6eUoKiE5tVqXwB';
const _meetupCode = '048213';
const _sessionCode = 'websess-7f3a9c';

void main() {
  group('meet-up code: the stylist UI only has an entry field', () {
    testWidgets(
        'stylist section never shows a code — even with a code in the '
        'payload, a stray issue action, or one held by the shared cubit',
        (tester) async {
      final repo = _MockAppointmentRepository();
      when(() => repo.issueMeetupCode('42')).thenAnswer(
        (_) async => ApiResult.success(
          data: MeetupCode(
            code: _meetupCode,
            expiresAt: DateTime.now().add(const Duration(minutes: 20)),
          ),
        ),
      );
      final bus = AppRefreshBus();
      addTearDown(bus.dispose);
      final cubit = AppointmentLifecycleCubit(repo, refreshBus: bus);
      // Worst case: a code is in the cubit's state.
      await cubit.issueMeetupCode('42');
      expect(cubit.state.meetupCode?.code, _meetupCode);

      final payload = v2StylistPayload(
        actions: const ['verify_meetup_code', 'issue_meetup_code'],
      )
        ..['appointment_code'] = 'SF-$_meetupCode'
        ..['completion_code'] = 'CP-$_meetupCode';

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: BlocProvider.value(
              value: cubit,
              child: SingleChildScrollView(
                child: StylistLifecycleSection(
                  appointment: StylistAppointment.fromJson(payload),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.text("Enter the customer's meet-up code"), findsOneWidget);
      expect(find.text('Show meet-up code'), findsNothing);
      for (final shown in [
        _meetupCode,
        _meetupCode.split('').join(' '),
      ]) {
        expect(find.textContaining(shown), findsNothing, reason: shown);
      }
      expect(
        find.byWidgetPredicate(
          (w) =>
              (w is Text && (w.data ?? '').contains(_meetupCode)) ||
              (w is RichText &&
                  w.text.toPlainText().replaceAll(' ', '').contains(
                        _meetupCode,
                      )),
        ),
        findsNothing,
      );

      // Drop the code's expiry timer before the test ends.
      await tester.pumpWidget(const SizedBox());
      await cubit.close();
    });

    test('stylist screens never reference a code field or the code card', () {
      final sources = [
        ...Directory('lib/features/appointments/stylist_appointments')
            .listSync(recursive: true)
            .whereType<File>()
            .where((f) => f.path.endsWith('.dart')),
        File(
          'lib/features/appointments/lifecycle/widgets/'
          'stylist_lifecycle_section.dart',
        ),
      ];
      expect(sources.length, greaterThan(3));
      final pattern = RegExp(
        r'\b(appointmentCode|completionCode|meetupCode|MeetupCodeCard|'
        r'issueMeetupCode)\b',
      );
      final hits = [
        for (final file in sources)
          for (final (i, line) in file.readAsLinesSync().indexed)
            if (pattern.hasMatch(line) && !line.trimLeft().startsWith('//'))
              '${file.path}:${i + 1}: ${line.trim()}',
      ];
      expect(hits, isEmpty, reason: hits.join('\n'));
    });
  });

  group('web views never carry the API token', () {
    // Was: WebSessionService's 404 legacy fallback was the one allowed
    // ?auth_token= URL. That fallback is gone; no code may build one.
    test('no code builds an ?auth_token= URL', () {
      final hits = [
        for (final file in Directory('lib')
            .listSync(recursive: true)
            .whereType<File>()
            .where((f) => f.path.endsWith('.dart')))
          for (final (i, line) in file.readAsLinesSync().indexed)
            if (line.contains("'auth_token'") || line.contains('auth_token='))
              if (!line.trimLeft().startsWith('//'))
                '${file.path}:${i + 1}',
      ];
      expect(hits, isEmpty);
    });

    test('the support web view opens the session-code URL', () {
      final source = File(
        'lib/core/presentation/widgets/support_webview_widget.dart',
      ).readAsStringSync();
      expect(source, contains('authenticatedUrl('));
      expect(source, isNot(contains('accessToken')));
    });
  });

  group('RedactingLogInterceptor: codes, share links, location, contact', () {
    late List<String> logs;

    Future<String> logOf(
      Future<Response<dynamic>> Function(Dio dio) call, {
      Object response = const {'data': <String, Object>{}},
    }) async {
      logs = [];
      final dio = Dio(BaseOptions(baseUrl: 'http://127.0.0.1:8002/api'))
        ..httpClientAdapter = _Adapter(response)
        ..interceptors.add(
          RedactingLogInterceptor(logPrint: (line) => logs.add('$line')),
        );
      await call(dio);
      return logs.join('\n');
    }

    test('meet-up code: issued (response) and verified (request body)',
        () async {
      final issued = await logOf(
        (dio) => dio.post<dynamic>('/customer/appointment/42/meetup-code'),
        response: {
          'data': {'code': _meetupCode, 'expires_at': '2026-11-28T12:50:00Z'},
        },
      );
      expect(issued, isNot(contains(_meetupCode)));
      expect(issued, contains('2026-11-28T12:50:00Z'));

      final verified = await logOf(
        (dio) => dio.post<dynamic>(
          '/stylist/appointment/42/meetup/verify',
          data: {'code': _meetupCode},
        ),
      );
      expect(verified, isNot(contains(_meetupCode)));
      expect(verified, contains('"code":"[REDACTED]"'));
    });

    test('web session code: response body and ?session_code= query',
        () async {
      final text = await logOf(
        (dio) => dio.post<dynamic>(
          '/user/web-session-code',
          queryParameters: {'session_code': _sessionCode},
        ),
        response: {
          'data': {'code': _sessionCode, 'expires_at': '2026-11-27T10:01:00Z'},
        },
      );
      expect(text, isNot(contains(_sessionCode)));
    });

    test('share link: the URL with its token in the create response',
        () async {
      final text = await logOf(
        (dio) => dio.post<dynamic>(
          '/appointments/42/shares',
          data: {'include_location': true, 'include_address': false},
        ),
        response: {
          'data': {
            'id': 7,
            'url': 'https://snipfair.com/s/$_shareToken',
            'expires_at': '2026-11-28T18:00:00Z',
            'include_location': true,
            'include_address': false,
          },
        },
      );
      expect(text, isNot(contains(_shareToken)));
    });

    test('share link: the token in the public share request path', () async {
      final text = await logOf(
        (dio) => dio.get<dynamic>('/public/appointment-shares/$_shareToken'),
        response: {
          'data': {'reference': 'SNP-0042', 'status_label': 'in_progress'},
        },
      );
      expect(text, isNot(contains(_shareToken)));
    });

    test('coordinates in pings and in the location read', () async {
      final ping = await logOf(
        (dio) => dio.post<dynamic>(
          '/appointments/42/location',
          data: {
            'latitude': -26.204103,
            'longitude': 28.047305,
            'accuracy': 12,
            'recorded_at': '2026-11-27T10:00:00Z',
          },
        ),
      );
      expect(ping, isNot(contains('26.204103')));
      expect(ping, isNot(contains('28.047305')));

      final read = await logOf(
        (dio) => dio.get<dynamic>('/appointments/42/location'),
        response: {
          'data': {
            'participants': [
              {
                'role': 'stylist',
                'sharing': true,
                'latitude': -33.918861,
                'longitude': 18.4233,
                'age_seconds': 20,
              },
            ],
          },
        },
      );
      expect(read, isNot(contains('33.918861')));
      expect(read, isNot(contains('18.4233')));
      expect(read, contains('"role":"stylist"'));
    });

    test('email / phone at any depth', () async {
      final text = await logOf(
        (dio) => dio.get<dynamic>('/customer/appointment/42'),
        response: {
          'data': {
            'customer': {
              'first_name': 'Thandi',
              'email': 'thandi@example.com',
              'phone': '+27820000000',
            },
          },
        },
      );
      expect(text, isNot(contains('thandi@example.com')));
      expect(text, isNot(contains('+27820000000')));
      expect(text, contains('Thandi'));
    });
  });
}
