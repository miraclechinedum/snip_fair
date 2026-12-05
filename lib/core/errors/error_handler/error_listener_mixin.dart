// ignore_for_file: always_use_package_imports

import 'package:snip_fair/core/errors/domain_error.dart';
import 'package:flutter/material.dart';

import '../../presentation/widgets/dialogs.dart';
import '../../utils/utils.dart';
import '../exception/remote_exception.dart';
import 'local/local_error_listener.dart';
import 'remote/remote_error_listener.dart';

mixin ErrorListenerMixin implements LocalErrorListener, RemoteErrorListener {
  @override
  void onHttpError(BuildContext context, String message) {
    _showErrorAlertDialog(context: context, message: message);
  }

  @override
  void onServerInternalError(BuildContext context, String message) {
    _showErrorAlertDialog(context: context, message: message);
  }

  @override
  void onNetworkError(BuildContext context, String message) {
    _showErrorAlertDialog(context: context, message: message);
  }

  @override
  void onNoInterNetConnectionError(BuildContext context, String message) {
    _showErrorAlertDialog(context: context, message: message);
  }

  @override
  void onSessionExpiredError(BuildContext context, String message) {
    _showErrorAlertDialog(
      context: context,
      message: message,
      onActionPressed: () {},
    );
  }

  @override
  void onServerError(
    BuildContext context,
    RemoteException exception,
  ) {
    // Known codes get their own wording (e.g. GOOGLE_SIGN_IN_UNAVAILABLE,
    // MAIL_DELIVERY_FAILED); otherwise the server's message. An empty server
    // message (e.g. a body with no "message") falls back too.
    final domain = DomainError.from(exception, fallback: '');
    final message = domain.message.isNotEmpty
        ? domain.message
        : exception.errorResponse?.message.trim() ?? '';
    _showErrorAlertDialog(
      context: context,
      message: message.isNotEmpty ? message : 'An unexpected error occurred',
    );
  }

  @override
  void onTimeoutError(BuildContext context, String message) {
    _showErrorAlertDialog(context: context, message: message);
  }

  @override
  void onUnexpectedError(BuildContext context, String message) {
    _showErrorAlertDialog(context: context, message: message);
  }

  void _showErrorAlertDialog({
    required BuildContext context,
    required String message,
    VoidCallback? onActionPressed,
  }) {
    AppHelper.showAppDialog<void>(
      context,
      barrierDismissible: true,
      OnFailDialogContent(
        subtext: message,
        onDoneCallback: (ctx) {
          onActionPressed?.call();
        },
      ),
    );
  }

  @override
  void onSharedPreferenceError(BuildContext context, String message) {
    _showErrorAlertDialog(context: context, message: message);
  }

  @override
  void onMappingPreferenceError(BuildContext context, String message) {
    _showErrorAlertDialog(context: context, message: message);
  }
}
