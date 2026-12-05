import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:snip_fair/core/presentation/theme/app_colors.dart';
import 'package:snip_fair/features/safety/cubit/appointment_safety_cubit.dart';
import 'package:snip_fair/features/safety/data/safety_copy.dart';
import 'package:snip_fair/features/safety/data/safety_models.dart';
import 'package:snip_fair/features/safety/services/appointment_location_sharing_service.dart';
import 'package:snip_fair/features/safety/services/safety_platform.dart';
import 'package:snip_fair/features/safety/widgets/safety_common.dart';

/// Seconds since [participant]'s fix, counting from the server's
/// `age_seconds` at fetch time.
int? locationAgeSeconds(
  LocationParticipant participant,
  DateTime fetchedAt,
  DateTime now,
) {
  final sinceFetch = now.difference(fetchedAt).inSeconds;
  final age = participant.ageSeconds;
  if (age != null) return age + (sinceFetch < 0 ? 0 : sinceFetch);
  final recordedAt = participant.recordedAt;
  if (recordedAt == null) return null;
  final seconds = now.difference(recordedAt).inSeconds;
  return seconds < 0 ? 0 : seconds;
}

/// Server `stale` flag, or older than the server's 5-minute threshold.
bool isLocationStale(LocationParticipant participant, int? ageSeconds) =>
    participant.stale || ageSeconds == null || ageSeconds > 300;

/// Appointment-bound location: this user's sharing controls and the
/// counterpart's last location. Shown only while `share_location` is
/// available.
class LocationSharingSection extends StatelessWidget {
  const LocationSharingSection({required this.counterpartyName, super.key});

  final String counterpartyName;

  Future<void> _start(BuildContext context) async {
    final cubit = context.read<AppointmentSafetyCubit>();
    final consent = await confirmSafetyAction(
      context,
      title: 'Share your location?',
      message: '${SafetyCopy.locationConsent(counterpartyName)}\n\n'
          '${SafetyCopy.locationBackgroundNote} You can stop at any time.',
      confirmLabel: 'Share my location',
    );
    // No consent: no permission prompt and nothing sent.
    if (!consent || !context.mounted) return;
    final outcome = await cubit.startSharing(consentConfirmed: true);
    if (!context.mounted) return;
    await _explainOutcome(context, outcome);
  }

  Future<void> _retryPermission(BuildContext context) async {
    final outcome =
        await context.read<AppointmentSafetyCubit>().retryPermission();
    if (!context.mounted) return;
    await _explainOutcome(context, outcome);
  }

  Future<void> _explainOutcome(
    BuildContext context,
    StartSharingOutcome outcome,
  ) async {
    final provider = SafetyDeps.locationProvider;
    switch (outcome) {
      case StartSharingOutcome.started:
        showSafetySnack(context, 'You are sharing your location.');
      case StartSharingOutcome.consentRequired:
        break;
      case StartSharingOutcome.permissionDenied:
        showSafetySnack(
          context,
          'Location permission is needed to share your location. Allow it '
          'and try again.',
        );
      case StartSharingOutcome.permissionDeniedForever:
        final open = await confirmSafetyAction(
          context,
          title: 'Location is turned off for Snipfair',
          message: 'To share your location, allow location access for '
              'Snipfair ("While using the app") in your phone settings.',
          confirmLabel: 'Open settings',
        );
        if (open) await provider.openAppSettings();
      case StartSharingOutcome.serviceDisabled:
        final open = await confirmSafetyAction(
          context,
          title: 'Location services are off',
          message: 'Turn on location services on your phone to share your '
              'location.',
          confirmLabel: 'Open settings',
        );
        if (open) await provider.openLocationSettings();
      case StartSharingOutcome.notAllowed:
        showSafetySnack(
          context,
          "Location sharing isn't available for this appointment right now.",
        );
      case StartSharingOutcome.failed:
        showSafetySnack(
          context,
          "Couldn't start sharing. Check your connection and try again.",
        );
    }
  }

  Future<void> _stop(BuildContext context) async {
    final ok = await context.read<AppointmentSafetyCubit>().stopSharing();
    if (!context.mounted) return;
    showSafetySnack(
      context,
      ok
          ? 'You stopped sharing your location.'
          : 'Location updates stopped on this phone. We could not reach '
              'Snipfair; sharing also ends when the appointment ends.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppointmentSafetyCubit>().state;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Location',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 8),
        _CounterpartLocation(name: counterpartyName),
        const SizedBox(height: 12),
        _MySharing(
          status: state.sharing,
          busy: state.sharingBusy,
          counterpartyName: counterpartyName,
          onStart: () => _start(context),
          onStop: () => _stop(context),
          onRetryPermission: () => _retryPermission(context),
        ),
      ],
    );
  }
}

class _CounterpartLocation extends StatelessWidget {
  const _CounterpartLocation({required this.name});

  final String name;

  @override
  Widget build(BuildContext context) {
    final cubit = context.watch<AppointmentSafetyCubit>();
    final snapshot = cubit.state.location;
    if (snapshot == null) {
      return Text(
        cubit.state.locationFailed
            ? "Couldn't load $name's location."
            : "Checking $name's location…",
        style: const TextStyle(color: AppColors.grey3),
      );
    }
    final participant = cubit.counterpartLocation;
    if (participant == null || !participant.hasPosition) {
      final label = participant != null &&
              !participant.sharing &&
              participant.recordedAt != null
          ? SafetyCopy.locationSharingStopped
          : SafetyCopy.locationNotSharing;
      return Text(
        '$name: $label',
        key: const ValueKey('counterpart-location-none'),
      );
    }

    final age =
        locationAgeSeconds(participant, snapshot.fetchedAt, DateTime.now());
    final stale = isLocationStale(participant, age);
    final accuracy = participant.accuracy;
    final details = [
      if (age != null) 'Last updated ${formatSafetyAge(age)}',
      if (accuracy != null) 'accurate to about ${accuracy.round()} m',
    ].join(' · ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          participant.sharing
              ? '$name is sharing their location'
              : '$name: ${SafetyCopy.locationSharingStopped} (last known '
                  'location)',
          key: const ValueKey('counterpart-location-title'),
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        if (details.isNotEmpty)
          Text(details, key: const ValueKey('counterpart-location-age')),
        if (stale || !participant.sharing)
          Container(
            key: const ValueKey('counterpart-location-stale'),
            margin: const EdgeInsets.only(top: 6),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: AppColors.warningBg,
              borderRadius: BorderRadius.circular(8),
            ),
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.warning_amber,
                  size: 18,
                  color: AppColors.warningText,
                ),
                SizedBox(width: 6),
                Flexible(
                  child: Text(
                    'STALE — ${SafetyCopy.locationStale}',
                    style: TextStyle(
                      color: AppColors.warningText,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        const SizedBox(height: 6),
        OutlinedButton.icon(
          key: const ValueKey('counterpart-open-maps'),
          style: OutlinedButton.styleFrom(
            minimumSize: const Size(kSafetyMinTapTarget, kSafetyMinTapTarget),
          ),
          onPressed: () async {
            final opened = await launchFirst(
              SafetyDeps.launcher,
              mapsUris(participant.latitude!, participant.longitude!),
            );
            if (!opened && context.mounted) {
              showSafetySnack(context, "Couldn't open a maps app.");
            }
          },
          icon: const Icon(Icons.map_outlined),
          label: Text(
            stale || !participant.sharing
                ? 'Open last known location in Maps'
                : 'Open in Maps',
          ),
        ),
      ],
    );
  }
}

class _MySharing extends StatelessWidget {
  const _MySharing({
    required this.status,
    required this.busy,
    required this.counterpartyName,
    required this.onStart,
    required this.onStop,
    required this.onRetryPermission,
  });

  final LocationSharingStatus status;
  final bool busy;
  final String counterpartyName;
  final VoidCallback onStart;
  final VoidCallback onStop;
  final VoidCallback onRetryPermission;

  @override
  Widget build(BuildContext context) {
    final children = <Widget>[];
    switch (status.phase) {
      case LocationSharingPhase.off:
        final reason = switch (status.stopReason) {
          LocationStopReason.appointmentEnded =>
            '${SafetyCopy.locationSharingStopped} — the appointment is no '
                'longer in progress.',
          LocationStopReason.serverStopped =>
            '${SafetyCopy.locationSharingStopped}.',
          LocationStopReason.user ||
          LocationStopReason.logout =>
            'You stopped sharing your location.',
          null => 'You are not sharing your location.',
        };
        children.addAll([
          Text(reason, key: const ValueKey('my-sharing-status')),
          const SizedBox(height: 8),
          FilledButton.icon(
            key: const ValueKey('location-share-start'),
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(kSafetyMinTapTarget),
              backgroundColor: AppColors.primaryColor,
            ),
            onPressed: busy ? null : onStart,
            icon: const Icon(Icons.my_location),
            label: const Text('Share my location'),
          ),
        ]);
      case LocationSharingPhase.active:
      case LocationSharingPhase.paused:
        final lastSent = status.lastSentAt;
        children.addAll([
          Text(
            status.phase == LocationSharingPhase.paused
                ? 'Sharing is paused while Snipfair is in the background.'
                : 'You are sharing your location with $counterpartyName.',
            key: const ValueKey('my-sharing-status'),
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          if (lastSent != null)
            Text(
              'Last sent '
              '${formatSafetyAge(DateTime.now().difference(lastSent).inSeconds)}',
            ),
          if (status.waitingToSend)
            const Text(
              "You're offline — your latest location will be sent when "
              'you reconnect.',
              style: TextStyle(color: AppColors.warningText),
            ),
          if (status.backingOff)
            const Text(
              'Updates are slowed down for a moment.',
              style: TextStyle(color: AppColors.grey3),
            ),
          const Text(
            SafetyCopy.locationBackgroundNote,
            style: TextStyle(color: AppColors.grey3),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            key: const ValueKey('location-share-stop'),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(kSafetyMinTapTarget),
              foregroundColor: kSafetyRed,
            ),
            onPressed: busy ? null : onStop,
            icon: const Icon(Icons.location_disabled),
            label: const Text('Stop sharing'),
          ),
        ]);
      case LocationSharingPhase.needsPermission:
        children.addAll([
          const Text(
            'Location sharing is on, but Snipfair cannot read your '
            'location. Allow location access to keep sharing.',
            key: ValueKey('my-sharing-status'),
          ),
          const SizedBox(height: 8),
          FilledButton(
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(kSafetyMinTapTarget),
              backgroundColor: AppColors.primaryColor,
            ),
            onPressed: busy ? null : onRetryPermission,
            child: const Text('Allow location'),
          ),
          TextButton(
            style: TextButton.styleFrom(
              minimumSize: const Size.fromHeight(kSafetyMinTapTarget),
              foregroundColor: kSafetyRed,
            ),
            onPressed: busy ? null : onStop,
            child: const Text('Stop sharing'),
          ),
        ]);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    );
  }
}
