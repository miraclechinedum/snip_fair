import 'dart:io' show Platform;
import 'dart:ui' show Rect;

import 'package:flutter/foundation.dart';
import 'package:injectable/injectable.dart';
import 'package:logger/logger.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

/// Opens `tel:` and maps links. A seam so tests record what would launch.
// ignore: one_member_abstracts
abstract class SafetyLauncher {
  Future<bool> launch(Uri uri);
}

/// `tel:10111`.
Uri telUri(String number) => Uri(scheme: 'tel', path: number);

/// Map links for a position, best first: the platform maps app, then a web
/// map that works everywhere.
List<Uri> mapsUris(double latitude, double longitude, {bool? isIOS}) {
  final ios = isIOS ?? (!kIsWeb && Platform.isIOS);
  final query = '$latitude,$longitude';
  return [
    if (ios)
      Uri.https('maps.apple.com', '/', {'q': query})
    else
      Uri(scheme: 'geo', path: query, queryParameters: {'q': query}),
    Uri.https('www.google.com', '/maps/search/', {'api': '1', 'query': query}),
  ];
}

/// Tries each of [uris] until one opens.
Future<bool> launchFirst(SafetyLauncher launcher, List<Uri> uris) async {
  for (final uri in uris) {
    if (await launcher.launch(uri)) return true;
  }
  return false;
}

/// Opens [Uri]s in the app that handles them (the dialer for `tel:`, the
/// maps app for a map link) — never in the browser or an in-app view.
@LazySingleton(as: SafetyLauncher)
class UrlSafetyLauncher implements SafetyLauncher {
  static final _log = Logger(printer: SimplePrinter());

  @override
  Future<bool> launch(Uri uri) async {
    try {
      final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!opened) _log.w('No app could open a ${uri.scheme}: link');
      return opened;
    } catch (error) {
      // Reported, and the caller tells the user (EmergencyDialer).
      _log.w('Opening a ${uri.scheme}: link failed: ${error.runtimeType} $error');
      return false;
    }
  }
}

/// What happened when the native share sheet was opened.
enum ShareSheetOutcome {
  /// The user picked a target.
  shared,

  /// The user closed the sheet without sharing. Not an error.
  dismissed,

  /// The sheet was shown, but the platform does not report the user's choice
  /// (common on Android). Not an error.
  unknown,

  /// The sheet could not be opened.
  failed,
}

/// The native share sheet (WhatsApp, Messages, Mail and any other installed
/// target). A seam so tests record what would be shared.
// ignore: one_member_abstracts
abstract class SafetyShareSheet {
  Future<ShareSheetOutcome> shareText(
    String text, {
    String? subject,
    Rect? origin,
  });
}

@LazySingleton(as: SafetyShareSheet)
class SharePlusShareSheet implements SafetyShareSheet {
  @override
  Future<ShareSheetOutcome> shareText(
    String text, {
    String? subject,
    Rect? origin,
  }) async {
    try {
      final result = await SharePlus.instance.share(
        // iPad needs an origin for the popover; phones ignore it.
        ShareParams(text: text, subject: subject, sharePositionOrigin: origin),
      );
      return switch (result.status) {
        ShareResultStatus.success => ShareSheetOutcome.shared,
        ShareResultStatus.dismissed => ShareSheetOutcome.dismissed,
        ShareResultStatus.unavailable => ShareSheetOutcome.unknown,
      };
    } catch (_) {
      return ShareSheetOutcome.failed;
    }
  }
}
