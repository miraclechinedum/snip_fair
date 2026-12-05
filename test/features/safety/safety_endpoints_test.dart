import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snip_fair/core/data/models/remote/mapper/error_response_mapper.dart';
import 'package:snip_fair/core/di/injector.dart';
import 'package:snip_fair/core/errors/exception/mapper/http_request_exception_mapper.dart';
import 'package:snip_fair/core/errors/exception/remote_exception.dart';
import 'package:snip_fair/core/network/api_result.dart';
import 'package:snip_fair/core/network/http_service.dart';
import 'package:snip_fair/features/safety/data/safety_failure.dart';
import 'package:snip_fair/features/safety/data/safety_models.dart';
import 'package:snip_fair/features/safety/data/safety_repository.dart';

/// Never a real host: every request is answered by [_FakeHttpService].
const _kBaseUrl = 'http://127.0.0.1:8002/api';

typedef _Reply = void Function(RequestOptions, RequestInterceptorHandler);

class _FakeHttpService implements HttpService {
  _FakeHttpService(this.reply);

  final _Reply reply;
  final requests = <RequestOptions>[];

  @override
  Dio retryingClient({bool requireAuth = true, bool optionalAuth = false}) =>
      client(requireAuth: requireAuth, optionalAuth: optionalAuth);

  @override
  Dio client({
    bool requireAuth = true,
    bool optionalAuth = false,
    bool isFormDataRequest = false,
  }) =>
      Dio(BaseOptions(baseUrl: _kBaseUrl))
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (options, handler) {
              requests.add(options);
              reply(options, handler);
            },
          ),
        );
}

_Reply _ok(int status, [Object? body]) => (options, handler) => handler.resolve(
      Response<Object?>(
        requestOptions: options,
        statusCode: status,
        data: body,
      ),
    );

_Reply _fail(int status, Map<String, dynamic> body) =>
    (options, handler) => handler.reject(
          DioException(
            requestOptions: options,
            type: DioExceptionType.badResponse,
            response: Response<Map<String, dynamic>>(
              requestOptions: options,
              statusCode: status,
              data: body,
            ),
          ),
        );

void main() {
  late _FakeHttpService http;
  late SafetyRemoteSource remote;

  void useTransport(_Reply reply) {
    http = _FakeHttpService(reply);
    getIt
      ..allowReassignment = true
      ..registerSingleton<HttpService>(http);
  }

  setUp(() {
    getIt
      ..allowReassignment = true
      ..registerSingleton<HttpRequestExceptionMapper>(
        HttpRequestExceptionMapper(ErrorResponseMapper()),
      );
    remote = SafetyRemoteSource();
  });

  tearDown(getIt.reset);

  T successOf<T>(ApiResult<T> result) => result.when(
        success: (data) => data,
        failure: (error) => fail('unexpected failure: $error'),
      );

  RemoteException failureOf<T>(ApiResult<T> result) => result.when(
        success: (data) => fail('expected a failure, got $data'),
        failure: (error) => error,
      );

  test('GET /safety/emergency-info', () async {
    useTransport(
      _ok(200, {
        'data': {
          'numbers': [
            {'label': 'SAPS', 'number': '10111'},
          ],
          'disclaimer': 'Snipfair is not an emergency service.',
          'monitoring_staffed': false,
        },
      }),
    );
    final info = successOf(await remote.getEmergencyInfo());
    expect(http.requests.single.path, '/safety/emergency-info');
    expect(info.numbers.single.number, '10111');
    expect(info.fromServer, isTrue);
    expect(
      SafetyRemoteSource.lastKnownEmergencyInfo.numbers.single.number,
      '10111',
    );
  });

  test('POST /safety/appointments/{id}/help (message optional)', () async {
    useTransport(
      _ok(201, {
        'data': {'reference': 'SC-77'},
      }),
    );
    expect(successOf(await remote.requestHelp('42')), 'SC-77');
    expect(http.requests.last.path, '/safety/appointments/42/help');
    expect(http.requests.last.method, 'POST');
    expect(http.requests.last.data, <String, dynamic>{});

    await remote.requestHelp('42', message: '  scared  ');
    expect(http.requests.last.data, {'message': 'scared'});
  });

  test('help failure surfaces as a failure', () async {
    useTransport(_fail(403, {'message': 'Not a participant'}));
    final error = failureOf(await remote.requestHelp('42'));
    expect(error.statusCode, 403);
  });

  group('POST /safety/reports (multipart)', () {
    late Directory dir;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('safety_evidence');
    });

    tearDown(() => dir.delete(recursive: true));

    test('fields, optional ids and evidence[] files', () async {
      final a = File('${dir.path}/a.jpg')..writeAsBytesSync([1, 2, 3]);
      final b = File('${dir.path}/b.pdf')..writeAsBytesSync([4, 5]);
      final form = await buildSafetyReportFormData(
        SafetyReportDraft(
          category: SafetyReportCategory.threats,
          description: '  He threatened me.  ',
          appointmentId: '42',
          reportedUserId: '77',
          evidencePaths: [a.path, b.path],
        ),
      );
      final fields = Map.fromEntries(form.fields);
      expect(fields, {
        'category': 'threats',
        'description': 'He threatened me.',
        'appointment_id': '42',
        'reported_user_id': '77',
      });
      expect(form.files.map((f) => f.key), ['evidence[]', 'evidence[]']);
      expect(form.files.map((f) => f.value.filename), ['a.jpg', 'b.pdf']);
    });

    test('no ids and no evidence: only category and description', () async {
      final form = await buildSafetyReportFormData(
        const SafetyReportDraft(
          category: SafetyReportCategory.other,
          description: 'Something else happened.',
        ),
      );
      expect(form.fields.map((f) => f.key), ['category', 'description']);
      expect(form.files, isEmpty);
    });

    test('posts to /safety/reports and parses the reference', () async {
      useTransport(
        _ok(201, {
          'data': {
            'reference': 'SC-9',
            'status': 'open',
            'category': 'harassment',
          },
        }),
      );
      final created = successOf(
        await remote.submitReport(
          const SafetyReportDraft(
            category: SafetyReportCategory.harassment,
            description: 'Repeated unwanted messages.',
          ),
        ),
      );
      expect(http.requests.single.path, '/safety/reports');
      expect(http.requests.single.data, isA<FormData>());
      expect(created.reference, 'SC-9');
    });
  });

  test('GET /safety/reports and /safety/reports/{reference}', () async {
    useTransport((options, handler) {
      if (options.path == '/safety/reports') {
        _ok(200, {
          'data': [
            {
              'reference': 'SC-1',
              'category': 'harassment',
              'status': 'under_review',
              'created_at': '2026-11-27T08:00:00Z',
              'appointment_id': 42,
            },
            {'category': 'other'},
          ],
        })(options, handler);
      } else {
        _ok(200, {
          'data': {
            'reference': 'SC-1',
            'status': 'resolved',
            'outcome_message': 'We spoke to the stylist.',
          },
        })(options, handler);
      }
    });
    final list = successOf(await remote.getReports());
    expect(list, hasLength(1));
    expect(list.single.appointmentId, '42');
    expect(safetyReportStatusLabel(list.single.status), 'Under review');

    final detail = successOf(await remote.getReport('SC-1'));
    expect(http.requests.last.path, '/safety/reports/SC-1');
    expect(detail.outcomeMessage, 'We spoke to the stylist.');
  });

  test('shares: create (no options), list, revoke one, revoke all', () async {
    useTransport((options, handler) {
      if (options.method == 'POST') {
        _ok(201, {
          'data': {
            'id': 3,
            'url': 'https://snipfair.test/s/tok',
            'expires_at': '2026-11-28T10:00:00Z',
          },
        })(options, handler);
      } else if (options.method == 'GET') {
        _ok(200, {
          'data': [
            {
              'id': 3,
              'created_at': '2026-11-27T08:00:00Z',
              'expires_at': '2026-11-28T10:00:00Z',
              'revoked_at': null,
              'view_count': 2,
              'active': true,
            },
          ],
        })(options, handler);
      } else if (options.path == '/appointments/42/shares') {
        _ok(200, {
          'data': {'revoked': 2},
        })(options, handler);
      } else {
        _ok(204)(options, handler);
      }
    });
    final created = successOf(await remote.createShare('42'));
    expect(http.requests.last.method, 'POST');
    expect(http.requests.last.path, '/appointments/42/shares');
    expect(http.requests.last.data, isNull, reason: 'no options are sent');
    expect(created.url, 'https://snipfair.test/s/tok');
    expect(created.toString(), isNot(contains('tok')));

    final shares = successOf(await remote.getShares('42'));
    expect(shares.single.viewCount, 2);

    expect(successOf(await remote.revokeShare('42', '3')), isTrue);
    expect(http.requests.last.method, 'DELETE');
    expect(http.requests.last.path, '/appointments/42/shares/3');

    expect(successOf(await remote.revokeAllShares('42')), 2);
    expect(http.requests.last.method, 'DELETE');
    expect(http.requests.last.path, '/appointments/42/shares');
  });

  test('location: sharing start/stop, ping body, 409 and 429', () async {
    useTransport(
      _ok(200, {
        'data': {'sharing': true},
      }),
    );
    expect(
      successOf(await remote.setLocationSharing('42', start: true)),
      isTrue,
    );
    expect(http.requests.last.path, '/appointments/42/location/sharing');
    expect(http.requests.last.data, {'action': 'start'});

    useTransport(_ok(202));
    await remote.sendLocation(
      '42',
      LocationFix(
        latitude: -26.2,
        longitude: 28.04,
        accuracy: 10,
        recordedAt: DateTime.utc(2026, 11, 27, 10),
      ),
    );
    expect(http.requests.single.path, '/appointments/42/location');
    expect(http.requests.single.data, {
      'latitude': -26.2,
      'longitude': 28.04,
      'accuracy': 10.0,
      'recorded_at': '2026-11-27T10:00:00.000Z',
    });

    useTransport(
      _fail(409, {'message': 'Not active', 'code': 'LOCATION_NOT_ACTIVE'}),
    );
    final notActive = failureOf(
      await remote.sendLocation(
        '42',
        LocationFix(latitude: 1, longitude: 1, recordedAt: DateTime.now()),
      ),
    );
    expect(
      classifySafetyFailure(notActive),
      SafetyFailureKind.locationNotActive,
    );

    useTransport(_fail(429, {'message': 'Too many'}));
    final tooFast = failureOf(
      await remote.sendLocation(
        '42',
        LocationFix(latitude: 1, longitude: 1, recordedAt: DateTime.now()),
      ),
    );
    expect(classifySafetyFailure(tooFast), SafetyFailureKind.rateLimited);
  });

  test('GET location parses participants and stale', () async {
    useTransport(
      _ok(200, {
        'data': {
          'participants': [
            {
              'role': 'stylist',
              'sharing': true,
              'latitude': -26.1,
              'longitude': 28.0,
              'accuracy': 25,
              'recorded_at': '2026-11-27T09:50:00Z',
              'age_seconds': 600,
              'stale': true,
            },
          ],
        },
      }),
    );
    final snapshot = successOf(await remote.getLocation('42'));
    final stylist = snapshot.forRole('stylist')!;
    expect(stylist.stale, isTrue);
    expect(stylist.ageSeconds, 600);
    expect(stylist.toString(), isNot(contains('-26.1')));
  });

  test('check-ins: pending and respond (extend only for still in progress)',
      () async {
    useTransport((options, handler) {
      if (options.method == 'GET') {
        _ok(200, {
          'data': [
            {
              'id': 5,
              'kind': 'end',
              'due_at': '2026-11-27T10:00:00Z',
              'options': ['safe', 'need_help', 'still_in_progress'],
            },
          ],
        })(options, handler);
      } else {
        _ok(200, {
          'data': {'id': 5, 'response': 'still_in_progress'},
        })(options, handler);
      }
    });
    final pending = successOf(await remote.getPendingCheckins('42'));
    expect(http.requests.last.path, '/appointments/42/checkins/pending');
    expect(pending.single.canExtend, isTrue);

    await remote.respondToCheckin(
      '42',
      '5',
      response: CheckinResponseKind.stillInProgress,
      extendMinutes: 30,
    );
    expect(http.requests.last.path, '/appointments/42/checkins/5/respond');
    expect(http.requests.last.data, {
      'response': 'still_in_progress',
      'extend_minutes': 30,
    });

    await remote.respondToCheckin(
      '42',
      '5',
      response: CheckinResponseKind.safe,
      extendMinutes: 30,
    );
    expect(http.requests.last.data, {'response': 'safe'});
  });

  test('blocks: list, block, unblock; USER_BLOCKED is recognised', () async {
    useTransport((options, handler) {
      if (options.method == 'GET') {
        _ok(200, {
          'data': [
            {'user_id': 77, 'name': 'Sam', 'avatar': null},
          ],
        })(options, handler);
      } else {
        _ok(options.method == 'POST' ? 201 : 204)(options, handler);
      }
    });
    final blocked = successOf(await remote.getBlockedUsers());
    expect(blocked.single.userId, '77');

    await remote.blockUser('77');
    expect(http.requests.last.path, '/blocks');
    expect(http.requests.last.data, {'user_id': 77});

    await remote.unblockUser('77');
    expect(http.requests.last.method, 'DELETE');
    expect(http.requests.last.path, '/blocks/77');

    useTransport(
      _fail(403, {'message': 'Blocked', 'code': 'USER_BLOCKED'}),
    );
    final error = failureOf(await remote.blockUser('77'));
    expect(isUserBlockedError(error), isTrue);
  });
}
