import 'package:flutter/material.dart';
import 'package:snip_fair/core/errors/exception/remote_exception.dart';
import 'package:snip_fair/core/errors/error_handler/error_handler.dart';
import 'package:snip_fair/core/errors/error_handler/remote/remote_error_listener.dart';

/// Shown when the request never reached the server: no connection, or nothing
/// listening at the API address (e.g. the local backend is not running).
const kUnreachableServerMessage = "We couldn't reach Snipfair. "
    'Check your internet connection and try again.';

class RemoteErrorHandler extends ErrorHandler<RemoteException, RemoteErrorListener> {
  @override
  void proceed(
    BuildContext context,
    RemoteException exception,
    RemoteErrorListener listener,
  ) {
    switch (exception.kind) {
      case RemoteExceptionKind.server:
        listener.onServerError(
          context,
          exception,
        );

      case RemoteExceptionKind.noInternet:
        listener.onNoInterNetConnectionError(
          context,
          kUnreachableServerMessage,
        );
      case RemoteExceptionKind.network:
        listener.onNetworkError(
          context,
          'Something went wrong. Please try again.',
        );
      case RemoteExceptionKind.timeout:
        listener.onTimeoutError(
          context,
          'Please check your network connection',
        );
      case RemoteExceptionKind.cancellation:
        break;
      case RemoteExceptionKind.unexpected:
        listener.onUnexpectedError(
          context,
          'An unexpected error occurred',
        );
      case RemoteExceptionKind.http:
        if (exception.isServerInternalError) {
          listener.onServerInternalError(
            context,
            'Server error',
          );
        } else {
          listener.onHttpError(
            context,
            'An unexpected error occurred',
          );
        }
    }
  }
}
