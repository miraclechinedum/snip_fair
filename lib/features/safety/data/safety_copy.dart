import 'package:snip_fair/features/safety/data/safety_models.dart';

/// Every user-facing safety sentence lives here so it can be checked in one
/// place.
///
/// Rules (SAFETY_ARCHITECTURE.md §0/§1): Snipfair is not an emergency
/// service. Copy never says that help was dispatched or is on the way, and
/// never implies anyone watches appointments live unless the server says
/// monitoring is staffed.
abstract final class SafetyCopy {
  static const sheetTitle = 'Safety';
  static const safetyButtonLabel = 'Safety';
  static const safetyButtonSemantics =
      'Safety. Call emergency numbers, report a safety concern to Snipfair, '
      'or share appointment details';

  static const emergencyHeading =
      'In immediate danger? Call emergency services now.';

  static const reportToSnipfairTitle = 'Report a safety concern to Snipfair';
  static const reportToSnipfairSubtitle =
      'Tell Snipfair something is wrong with this appointment. Our team will '
      'review it.';
  static const reportToSnipfairHint =
      'What is happening? (optional — you can leave this empty)';

  static const shareDetailsTitle = 'Share appointment details';
  static const shareDetailsSubtitle =
      'Send a link to someone you trust so they know where you are booked.';

  /// Built-in disclaimer, used when the API sends none (or offline).
  static const defaultDisclaimer =
      'Snipfair is not an emergency service. If you are in danger, call 10111 '
      '(SAPS) or 112 now. Reports sent to Snipfair are reviewed by our team, '
      'but we cannot respond immediately.';

  /// The honest confirmation after a help request or an "I need help"
  /// check-in answer.
  static String helpConfirmation(String? reference) {
    final ref = reference == null || reference.trim().isEmpty
        ? ''
        : ' (reference ${reference.trim()})';
    return 'Your report has been sent to Snipfair$ref. Our team will review '
        'it. Snipfair is not an emergency service — if you are in danger, '
        'call 10111 or 112.';
  }

  static const helpFailed =
      "We couldn't send your report to Snipfair. Please try again. If you are "
      'in danger, call 10111 or 112 now.';

  /// Report form confirmation.
  static String reportConfirmation(String? reference) =>
      helpConfirmation(reference);

  static const checkinTitle = 'Quick check-in: are you OK?';
  static const checkinSafe = "I'm safe";
  static const checkinNeedHelp = 'I need help';
  static const checkinStillInProgress = 'Still in progress';
  static const checkinAlreadyAnswered =
      'This check-in was already answered or has expired.';
  static const checkinFailed =
      "We couldn't send your answer. Please try again.";

  static const locationBackgroundNote =
      'Location updates pause when Snipfair is in the background.';

  static String locationConsent(String counterparty) =>
      'Share my location with $counterparty and anyone you share a link '
      'with until this appointment ends.';

  static const locationStale = 'Location may be out of date';
  static const locationNotSharing = 'Not sharing';
  static const locationSharingStopped = 'Sharing stopped';

  static const dialerUnavailableTitle = 'Unable to open the phone dialer';

  static String dialerUnavailable(String number) =>
      'Unable to open the phone dialer. Please dial $number manually.';

  static const blockedByThemMessage =
      'Messaging is unavailable because this user has blocked you.';

  static String blockedByMeMessage(String name) =>
      'You blocked $name. Unblock them to send messages.';

  static const blockedChatMessage =
      "Messaging isn't available for this conversation. If you blocked this "
      'person, you can unblock them in Account › Blocked users.';

  static String blockExplanation(String name) =>
      '$name will not be able to book with you or message you, and you will '
      'not be able to book with or message them. Existing bookings are not '
      'cancelled — manage them from your appointments. You can unblock them '
      'any time from Account › Blocked users.';

  /// Phrases that must never appear in safety copy.
  static const forbiddenPhrases = [
    'dispatched',
    'on the way',
    'on its way',
    'help is coming',
    'help is on',
    'police have been',
    'emergency services have been',
    'we are watching',
    'tracking you',
  ];

  /// Additionally forbidden while `monitoring_staffed` is false.
  static const forbiddenWithoutMonitoring = [
    'monitoring',
    'monitored',
    'monitor ',
    'watching',
    '24/7',
    'live support',
    'in real time',
  ];

  /// True when [text] contains wording safety copy must never use.
  static bool violatesPolicy(String text, {required bool monitoringStaffed}) {
    final lower = text.toLowerCase();
    if (forbiddenPhrases.any(lower.contains)) return true;
    if (!monitoringStaffed && forbiddenWithoutMonitoring.any(lower.contains)) {
      return true;
    }
    return false;
  }

  /// The API disclaimer when present and within policy, else the built-in
  /// wording.
  static String disclaimerFor(EmergencyInfo info) {
    final fromApi = info.disclaimer?.trim();
    if (fromApi == null || fromApi.isEmpty) return defaultDisclaimer;
    if (violatesPolicy(fromApi, monitoringStaffed: info.monitoringStaffed)) {
      return defaultDisclaimer;
    }
    return fromApi;
  }

  /// The message handed to the share sheet: a fixed sentence and the link.
  /// Never a phone number, email, code, address or id — the recipient sees
  /// the details on the read-only page the link opens.
  static String shareMessage(String url) =>
      "I'm sharing my Snipfair appointment with you. You can view the "
      'appointment details here: $url';

  static const shareSubject = 'My Snipfair appointment';

  static const shareAppointmentLabel = 'Share appointment';
  static const sharingInProgressLabel = 'Preparing link…';
  static const stopSharingLabel = 'Stop sharing';
  static const stopSharingTitle = 'Stop sharing this appointment?';
  static const stopSharingMessage =
      'Links you sent for this appointment will stop working. You can share '
      'again later.';
  static const sharingStopped =
      'Sharing stopped. Your links for this appointment no longer work.';
  static const stopSharingFailed =
      "We couldn't stop sharing. Please try again.";
  static const shareFailed =
      "Something went wrong and we couldn't create a link. Please try again.";
  static const shareEnded =
      'This appointment has ended and can no longer be shared.';
  static const shareCanceled =
      "This appointment was cancelled, so it can't be shared.";
  static const shareUnauthorized =
      "You can't share this appointment from this account.";
  static const shareOffline =
      "You're offline. Connect to the internet and try again.";
  static const shareNotAvailable =
      "This appointment can't be shared in its current state.";
  static const shareRateLimited =
      'Too many attempts. Please wait a minute and try again.';
  static const shareLimitReached =
      'You already have 5 active links for this appointment. Tap '
      '"Stop sharing" to turn them off, then share again.';
  static const shareInvalidLink =
      "We couldn't create a valid link. Please try again.";
  static const shareSheetUnavailable =
      "Sharing isn't available on this device right now.";
}
