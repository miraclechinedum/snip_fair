import 'dart:async';

import 'package:bloc/bloc.dart';
import 'package:equatable/equatable.dart';
import 'package:snip_fair/core/network/api_result.dart';
import 'package:snip_fair/core/services/app_refresh_bus.dart';
import 'package:snip_fair/features/safety/data/safety_failure.dart';
import 'package:snip_fair/features/safety/data/safety_models.dart';
import 'package:snip_fair/features/safety/data/safety_repository.dart';
import 'package:snip_fair/features/safety/services/appointment_location_sharing_service.dart';

class AppointmentSafetyState extends Equatable {
  const AppointmentSafetyState({
    this.emergencyInfo = EmergencyInfo.fallback,
    this.checkins = const [],
    this.busyCheckinId,
    this.location,
    this.locationLoading = false,
    this.locationFailed = false,
    this.sharing = const LocationSharingStatus(),
    this.sharingBusy = false,
  });

  final EmergencyInfo emergencyInfo;
  final List<PendingCheckin> checkins;

  /// The check-in whose answer is being sent.
  final String? busyCheckinId;
  final AppointmentLocationSnapshot? location;
  final bool locationLoading;

  /// The last location fetch failed (the previous snapshot is kept).
  final bool locationFailed;

  /// This user's own sharing.
  final LocationSharingStatus sharing;
  final bool sharingBusy;

  AppointmentSafetyState copyWith({
    EmergencyInfo? emergencyInfo,
    List<PendingCheckin>? checkins,
    String? busyCheckinId,
    bool clearBusyCheckin = false,
    AppointmentLocationSnapshot? location,
    bool? locationLoading,
    bool? locationFailed,
    LocationSharingStatus? sharing,
    bool? sharingBusy,
  }) =>
      AppointmentSafetyState(
        emergencyInfo: emergencyInfo ?? this.emergencyInfo,
        checkins: checkins ?? this.checkins,
        busyCheckinId:
            clearBusyCheckin ? null : busyCheckinId ?? this.busyCheckinId,
        location: location ?? this.location,
        locationLoading: locationLoading ?? this.locationLoading,
        locationFailed: locationFailed ?? this.locationFailed,
        sharing: sharing ?? this.sharing,
        sharingBusy: sharingBusy ?? this.sharingBusy,
      );

  @override
  List<Object?> get props => [
        emergencyInfo,
        checkins,
        busyCheckinId,
        location,
        locationLoading,
        locationFailed,
        sharing,
        sharingBusy,
      ];
}

enum CheckinOutcome { answered, needHelpSent, alreadyAnswered, failed }

class HelpRequestResult {
  const HelpRequestResult.sent(this.reference) : sent = true;
  const HelpRequestResult.failed()
      : sent = false,
        reference = null;

  final bool sent;
  final String? reference;
}

/// State behind one appointment's safety panel: emergency numbers, pending
/// check-ins, the counterpart's last location and this user's sharing.
///
/// Created by the panel's `BlocProvider`; polls the location only while
/// [canPoll] says the panel is visible and the app is in the foreground.
class AppointmentSafetyCubit extends Cubit<AppointmentSafetyState> {
  AppointmentSafetyCubit({
    required this.appointmentId,
    required this.viewerRole,
    required SafetyRepository repository,
    required AppointmentLocationSharingService sharingService,
    AppRefreshBus? refreshBus,
    SafetyTimerFactory? timerFactory,
    bool Function()? canPoll,
  })  : _repository = repository,
        _sharingService = sharingService,
        _timer = timerFactory ?? Timer.new,
        _canPoll = canPoll ?? (() => true),
        super(
          AppointmentSafetyState(
            emergencyInfo: SafetyRemoteSource.lastKnownEmergencyInfo,
            sharing: sharingService.statusFor(appointmentId),
          ),
        ) {
    _refresh = CoalescedRefresh(() async {
      await Future.wait([
        loadCheckins(),
        if (_locationEnabled) refreshLocation(),
      ]);
    });
    _refreshSub = (refreshBus ?? registeredRefreshBus)
        ?.on({RefreshKind.safety, RefreshKind.appointmentDetail})
        .where((topic) => topic.concernsAppointment(appointmentId))
        .listen((_) => _refresh.request());
    _sharingSub = sharingService.changes
        .where((id) => id == appointmentId)
        .listen((_) => _emitSharing());
  }

  static const locationPollInterval = Duration(seconds: 60);

  final String appointmentId;

  /// `customer` or `stylist`.
  final String viewerRole;
  final SafetyRepository _repository;
  final AppointmentLocationSharingService _sharingService;
  final SafetyTimerFactory _timer;
  final bool Function() _canPoll;
  late final CoalescedRefresh _refresh;
  StreamSubscription<RefreshTopic>? _refreshSub;
  StreamSubscription<String>? _sharingSub;
  Timer? _pollTimer;
  bool _locationEnabled = false;
  String? _status;

  String get counterpartRole =>
      viewerRole == 'stylist' ? 'customer' : 'stylist';

  LocationParticipant? get counterpartLocation =>
      state.location?.forRole(counterpartRole);

  void _emitSharing() {
    if (isClosed) return;
    emit(state.copyWith(sharing: _sharingService.statusFor(appointmentId)));
  }

  /// First load. [locationEnabled]: `share_location` is available.
  Future<void> start({
    required String status,
    required bool locationEnabled,
  }) async {
    _status = status;
    _locationEnabled = locationEnabled;
    _sharingService.onAppointmentStatus(appointmentId, status);
    _emitSharing();
    if (locationEnabled) _schedulePoll();
    await Future.wait([
      loadEmergencyInfo(),
      loadCheckins(),
      if (locationEnabled) refreshLocation(),
    ]);
  }

  /// The detail screen rebuilt with new appointment data.
  void updateAppointment({
    required String status,
    required bool locationEnabled,
  }) {
    final changed = status != _status || locationEnabled != _locationEnabled;
    _status = status;
    _sharingService.onAppointmentStatus(appointmentId, status);
    if (!changed) return;
    _locationEnabled = locationEnabled;
    if (locationEnabled) {
      _schedulePoll();
      unawaited(refreshLocation());
    } else {
      _pollTimer?.cancel();
      _pollTimer = null;
    }
    _emitSharing();
  }

  void _schedulePoll() {
    _pollTimer?.cancel();
    _pollTimer = _timer(locationPollInterval, () {
      if (isClosed || !_locationEnabled) return;
      if (_canPoll() && _sharingService.isForeground) {
        unawaited(refreshLocation(silent: true));
      }
      _schedulePoll();
    });
  }

  Future<void> loadEmergencyInfo() async {
    final result = await _repository.getEmergencyInfo();
    if (isClosed) return;
    result.when(
      success: (info) => emit(state.copyWith(emergencyInfo: info)),
      // Offline: the built-in numbers stay.
      failure: (_) {},
    );
  }

  Future<void> loadCheckins() async {
    final result = await _repository.getPendingCheckins(appointmentId);
    if (isClosed) return;
    result.when(
      success: (checkins) => emit(state.copyWith(checkins: checkins)),
      failure: (_) {},
    );
  }

  Future<CheckinOutcome> respondToCheckin(
    PendingCheckin checkin,
    CheckinResponseKind response, {
    int? extendMinutes,
  }) async {
    if (state.busyCheckinId != null) return CheckinOutcome.failed;
    emit(state.copyWith(busyCheckinId: checkin.id));
    final result = await _repository.respondToCheckin(
      appointmentId,
      checkin.id,
      response: response,
      extendMinutes: extendMinutes,
    );
    if (isClosed) return CheckinOutcome.failed;
    return result.when(
      success: (_) {
        emit(
          state.copyWith(
            checkins: state.checkins.where((c) => c.id != checkin.id).toList(),
            clearBusyCheckin: true,
          ),
        );
        // Help places a safety hold; an extension moves the expected end.
        publishRefresh([RefreshTopic.appointmentDetail(appointmentId)]);
        return response == CheckinResponseKind.needHelp
            ? CheckinOutcome.needHelpSent
            : CheckinOutcome.answered;
      },
      failure: (error) {
        emit(state.copyWith(clearBusyCheckin: true));
        switch (classifySafetyFailure(error)) {
          case SafetyFailureKind.conflict:
          case SafetyFailureKind.notFound:
          case SafetyFailureKind.validation:
            // Already answered, expired, or a duplicate push.
            unawaited(loadCheckins());
            return CheckinOutcome.alreadyAnswered;
          // ignore: no_default_cases
          default:
            return CheckinOutcome.failed;
        }
      },
    );
  }

  Future<HelpRequestResult> requestHelp({String? message}) async {
    final result = await _repository.requestHelp(
      appointmentId,
      message: message,
    );
    return result.when(
      success: (reference) {
        publishRefresh([
          RefreshTopic.appointmentDetail(appointmentId),
          const RefreshTopic.safety(),
        ]);
        return HelpRequestResult.sent(reference);
      },
      failure: (_) => const HelpRequestResult.failed(),
    );
  }

  Future<void> refreshLocation({bool silent = false}) async {
    if (!silent && !isClosed) emit(state.copyWith(locationLoading: true));
    final result = await _repository.getLocation(appointmentId);
    if (isClosed) return;
    result.when(
      success: (snapshot) {
        emit(
          state.copyWith(
            location: snapshot,
            locationLoading: false,
            locationFailed: false,
          ),
        );
        final mine = snapshot.forRole(viewerRole);
        final status = _status;
        if (mine != null && mine.sharing && status != null) {
          unawaited(
            _sharingService.resumeIfServerSharing(
              appointmentId,
              viewerRole: viewerRole,
              status: status,
            ),
          );
        }
      },
      failure: (_) => emit(
        state.copyWith(locationLoading: false, locationFailed: true),
      ),
    );
  }

  /// Starts sharing after the explicit consent ([consentConfirmed]).
  Future<StartSharingOutcome> startSharing({
    required bool consentConfirmed,
  }) async {
    emit(state.copyWith(sharingBusy: true));
    final outcome = await _sharingService.start(
      appointmentId,
      viewerRole: viewerRole,
      consentConfirmed: consentConfirmed,
    );
    if (!isClosed) {
      emit(
        state.copyWith(
          sharingBusy: false,
          sharing: _sharingService.statusFor(appointmentId),
        ),
      );
    }
    return outcome;
  }

  Future<StartSharingOutcome> retryPermission() async {
    final outcome = await _sharingService.retryPermission(appointmentId);
    _emitSharing();
    return outcome;
  }

  Future<bool> stopSharing() async {
    emit(state.copyWith(sharingBusy: true));
    final ok = await _sharingService.stop(appointmentId);
    if (!isClosed) {
      emit(
        state.copyWith(
          sharingBusy: false,
          sharing: _sharingService.statusFor(appointmentId),
        ),
      );
    }
    return ok;
  }

  @override
  Future<void> close() async {
    _pollTimer?.cancel();
    _refresh.dispose();
    await _refreshSub?.cancel();
    await _sharingSub?.cancel();
    return super.close();
  }
}
