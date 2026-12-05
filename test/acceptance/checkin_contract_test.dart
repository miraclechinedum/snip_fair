import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snip_fair/core/data/models/remote/mapper/error_response_mapper.dart';
import 'package:snip_fair/core/di/injector.dart';
import 'package:snip_fair/core/errors/exception/mapper/http_request_exception_mapper.dart';
import 'package:snip_fair/core/network/http_service.dart';
import 'package:snip_fair/features/safety/data/safety_copy.dart';
import 'package:snip_fair/features/safety/data/safety_models.dart';
import 'package:snip_fair/features/safety/data/safety_repository.dart';

/// Boundary 3 at the wire: each check-in option posts the contract value
/// (SAFETY_ARCHITECTURE.md §4 Check-ins). The UI → option mapping is proven
/// in test/features/safety/safety_panel_widget_test.dart (check-ins group).

/// Never a real host: every request is answered locally.
class _FakeHttpService implements HttpService {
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
      Dio(BaseOptions(baseUrl: 'http://127.0.0.1:8002/api'))
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (options, handler) {
              requests.add(options);
              handler.resolve(
                Response<Object?>(
                  requestOptions: options,
                  statusCode: 200,
                  data: {
                    'data': {
                      'id': 5,
                      'response': (options.data as Map?)?['response'],
                      'responded_at': '2026-11-27T10:00:00Z',
                      'safety_case_reference': 'SC-ABCDEFGHJK',
                    },
                  },
                ),
              );
            },
          ),
        );
}

void main() {
  late _FakeHttpService http;
  late SafetyRemoteSource remote;

  setUp(() {
    http = _FakeHttpService();
    getIt
      ..allowReassignment = true
      ..registerSingleton<HttpRequestExceptionMapper>(
        HttpRequestExceptionMapper(ErrorResponseMapper()),
      )
      ..registerSingleton<HttpService>(http);
    remote = SafetyRemoteSource();
  });

  tearDown(getIt.reset);

  test('wire values are exactly safe / need_help / still_in_progress', () {
    expect(
      CheckinResponseKind.values.map((k) => k.apiValue),
      ['safe', 'need_help', 'still_in_progress'],
    );
  });

  for (final (kind, body) in [
    (CheckinResponseKind.safe, {'response': 'safe'}),
    (CheckinResponseKind.needHelp, {'response': 'need_help'}),
    (
      CheckinResponseKind.stillInProgress,
      {'response': 'still_in_progress', 'extend_minutes': 45},
    ),
  ]) {
    test('${kind.apiValue} → POST /appointments/42/checkins/5/respond $body',
        () async {
      await remote.respondToCheckin(
        '42',
        '5',
        response: kind,
        extendMinutes: 45,
      );
      final request = http.requests.single;
      expect(request.method, 'POST');
      expect(request.path, '/appointments/42/checkins/5/respond');
      expect(request.data, body);
    });
  }

  test('need_help confirmation never claims dispatch or monitoring', () {
    for (final reference in [null, 'SC-ABCDEFGHJK']) {
      final text = SafetyCopy.helpConfirmation(reference);
      expect(
        SafetyCopy.violatesPolicy(text, monitoringStaffed: false),
        isFalse,
      );
      expect(text, contains('not an emergency service'));
      expect(text, contains('10111'));
    }
  });
}
