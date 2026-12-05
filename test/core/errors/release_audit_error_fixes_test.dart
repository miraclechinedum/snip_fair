import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:snip_fair/core/data/models/remote/mapper/error_response_mapper.dart';
import 'package:snip_fair/core/errors/domain_error.dart';
import 'package:snip_fair/core/errors/exception/mapper/http_request_exception_mapper.dart';
import 'package:snip_fair/core/errors/exception/remote_exception.dart';
import 'package:snip_fair/core/utils/profile_photo_picker.dart';

/// Fixes from the testing-release readiness audit.
void main() {
  final mapper = HttpRequestExceptionMapper(ErrorResponseMapper());
  final options = RequestOptions(path: '/login');

  group('offline and timeout errors are reported every time', () {
    test('two identical failures in a row are distinct objects', () {
      // BaseStatelessPage shows an error only when the state's exception
      // changes; a shared const instance made the second offline tap silent.
      for (final type in [
        DioExceptionType.connectionError,
        DioExceptionType.connectionTimeout,
        DioExceptionType.receiveTimeout,
      ]) {
        final first =
            mapper.map(DioException(requestOptions: options, type: type));
        final second =
            mapper.map(DioException(requestOptions: options, type: type));
        expect(first.kind, second.kind);
        expect(identical(first, second), isFalse, reason: '$type');
        expect(first == second, isFalse, reason: '$type');
      }
      final a = mapper.map(
        DioException(
          requestOptions: options,
          error: const SocketException('down'),
        ),
      );
      final b = mapper.map(
        DioException(
          requestOptions: options,
          error: const SocketException('down'),
        ),
      );
      expect(a.kind, RemoteExceptionKind.noInternet);
      expect(a == b, isFalse);
    });
  });

  group('an unreadable error body never shows placeholder text', () {
    for (final (label, body) in [
      ('an HTML page', '<html>Bad gateway</html>' as Object),
      ('a JSON array', <Object>['unexpected']),
    ]) {
      test('$label error body maps to the screen fallback', () {
        final error = mapper.map(
          DioException(
            requestOptions: options,
            type: DioExceptionType.badResponse,
            response: Response<Object>(
              requestOptions: options,
              statusCode: 502,
              data: body,
            ),
          ),
        );
        final message =
            DomainError.from(error, fallback: "We couldn't load this.").message;
        expect(message, "We couldn't load this.");
      });
    }
  });

  group('profile photo picker', () {
    test('asks for a downscaled photo and returns its path', () async {
      expect(kProfilePhotoMaxDimension, lessThanOrEqualTo(2048));
      expect(kProfilePhotoQuality, lessThan(100));
      final path = await pickProfilePhoto(
        pick: () async => XFile('/tmp/photo.jpg'),
        notify: (_) async => fail('no message on success'),
      );
      expect(path, '/tmp/photo.jpg');
    });

    test('cancelling returns null without a message', () async {
      final path = await pickProfilePhoto(
        pick: () async => null,
        notify: (_) async => fail('no message on cancel'),
      );
      expect(path, isNull);
    });

    test('denied photo access tells the user instead of failing silently',
        () async {
      final messages = <String>[];
      final path = await pickProfilePhoto(
        pick: () async => throw PlatformException(code: 'photo_access_denied'),
        notify: (m) async => messages.add(m),
      );
      expect(path, isNull);
      expect(messages, [kPhotoAccessDeniedMessage]);
    });

    test('any other picker failure shows a retry message', () async {
      final messages = <String>[];
      final path = await pickProfilePhoto(
        pick: () async => throw PlatformException(code: 'invalid_image'),
        notify: (m) async => messages.add(m),
      );
      expect(path, isNull);
      expect(messages, [kPhotoPickFailedMessage]);
    });
  });
}
