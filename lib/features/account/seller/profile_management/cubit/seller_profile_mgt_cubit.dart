import 'package:snip_fair/core/errors/domain_error.dart';
import 'dart:async';

import 'package:bloc/bloc.dart';
import 'package:equatable/equatable.dart';
import 'package:fluttertoast/fluttertoast.dart';
import 'package:injectable/injectable.dart';
import 'package:snip_fair/core/domain/entities/geo_place.dart';
import 'package:snip_fair/core/data/repositories/profile_repository.dart';
import 'package:snip_fair/core/domain/entities/stylist_earnings/stylist_earnings.dart';
import 'package:snip_fair/core/domain/entities/stylist_profile_details/stylist_profile_details.dart';
import 'package:snip_fair/core/domain/entities/stylist_account/stylist_account_status.dart';
import 'package:snip_fair/core/domain/entities/stylist_stats/stylist_stats.dart';
import 'package:snip_fair/core/network/api_result.dart';
import 'package:snip_fair/core/services/app_refresh_bus.dart';
import 'package:snip_fair/core/services/session_status_holder.dart';
import 'package:snip_fair/core/utils/base/process_state.dart';
import 'package:snip_fair/core/utils/profile_photo_picker.dart';

part 'seller_profile_mgt_state.dart';

@Injectable()
class SellerProfileMgtCubit extends Cubit<SellerProfileMgtState> {
  SellerProfileMgtCubit(
    this._profileRepository, {
    AppRefreshBus? refreshBus,
    SessionStatusHolder? sessionStatus,
  })  : _sessionStatus = sessionStatus,
        super(const SellerProfileMgtState.initial()) {
    // A `stylist_approved` / `identity` push maps to the profile topic: the
    // approval handler already set `status='approved'` and
    // `is_available=true` server-side, so a silent re-fetch updates the
    // availability toggle and status card without any UI action.
    _profileRefresh = CoalescedRefresh(() async {
      if (!_mayRefresh) return;
      await getProfileDetails(true);
    });
    _statsRefresh = CoalescedRefresh(() async {
      if (!_mayRefresh) return;
      await getStats();
    });
    _refreshSub = (refreshBus ?? registeredRefreshBus)?.stream.listen((topic) {
      switch (topic.kind) {
        case RefreshKind.profile:
          _profileRefresh.request();
        case RefreshKind.dashboard:
        case RefreshKind.earnings:
          _statsRefresh.request();
        // ignore: no_default_cases
        default:
          break;
      }
    });
  }

  final ProfileRepository _profileRepository;
  final SessionStatusHolder? _sessionStatus;
  late final CoalescedRefresh _profileRefresh;
  late final CoalescedRefresh _statsRefresh;
  StreamSubscription<RefreshTopic>? _refreshSub;

  /// Stylist data only, and never after close.
  bool get _mayRefresh {
    if (isClosed) return false;
    final session = _sessionStatus ?? registeredSessionStatus;
    return session == null || session.isStylist;
  }

  @override
  Future<void> close() async {
    await _refreshSub?.cancel();
    _profileRefresh.dispose();
    _statsRefresh.dispose();
    return super.close();
  }

  Future<void> getProfileDetails([bool silent = false]) async {
    final previous = state.profileDetails;
    if (!silent) {
      emit(state.copyWith(profileDetails: const ProcessState.loading()));
    }
    final result = await _profileRepository.getStylistProfile();
    await result.when(
      success: (profile) async {
        emit(
          state.copyWith(
            profileDetails: ProcessState.success(profile),
            // Keep the last known verdict if this response lacks one.
            stylistAccount: profile.stylistAccount,
          ),
        );
      },
      failure: (error) {
        if (error.code == 'VERIFY_EMAIL') {
          // An unverified-email stylist cannot read this endpoint yet. That
          // is an expected step, not an error: keep whatever was loaded and
          // the account status received when signing in.
          emit(state.copyWith(profileDetails: previous));
          return;
        }
        if (!silent) {
          emit(state.copyWith(profileDetails: ProcessState.error(error)));
        }
      },
    );
  }

  /// Submits a complete profile for admin approval.
  ///
  /// Laravel has no separate submit endpoint: every profile-changing call
  /// re-checks the requirements and, when all are complete and the status is
  /// `unverified` or `rejected`, sets it to `pending` and notifies the
  /// admins. This sends that call with nothing changed — the stored business
  /// name, no socials, no media — then re-reads the backend's verdict.
  Future<void> submitForApproval() async {
    if (state.submitForApprovalState.isLoading) return;
    emit(
      state.copyWith(submitForApprovalState: const ProcessState.loading()),
    );
    final businessName =
        state.profileDetails.data?.user?.stylistProfile?.businessName ?? '';
    final result = await _profileRepository.updateStylistProfile(
      // Empty is ignored by the backend (`?: existing`), never cleared.
      businessName: businessName,
    );
    await result.when(
      success: (_) async {
        await getProfileDetails(true);
        final pending =
            state.stylistAccount?.state == StylistAccountState.pendingApproval;
        emit(
          state.copyWith(
            submitForApprovalState: ProcessState.success(pending),
          ),
        );
      },
      failure: (error) async {
        emit(
          state.copyWith(submitForApprovalState: ProcessState.error(error)),
        );
      },
    );
  }

  /// Seeds the activation status from a login/registration response, before
  /// `GET /stylist/profile` is reachable (e.g. the email is unverified).
  void seedStylistAccount(StylistAccountStatus? account) {
    if (account == null) return;
    emit(state.copyWith(stylistAccount: account));
  }

  Future<void> getStats() async {
    // A refresh keeps the figures on screen (no blank "....." and no false
    // "R0" if it fails): loading and error carry the previous data.
    final previous = state.stylistStats.data;
    emit(state.copyWith(stylistStats: ProcessState.loading(previous)));

    final result = await _profileRepository.getStylistStats();
    await result.when(
      success: (stats) async {
        emit(
          state.copyWith(stylistStats: ProcessState.success(stats)),
        );
      },
      failure: (error) {
        emit(state.copyWith(stylistStats: ProcessState.error(error, previous)));
      },
    );
  }

  Future<void> updateLocationSettings({
    required String address,
    required bool useLocation,
    GeoPlace? addressPlace,
  }) async {
    emit(
      state.copyWith(
        updateLocationSettingsState: const ProcessState.loading(),
      ),
    );

    final result = await _profileRepository.updateUser(
      useLocation: useLocation,
      address: address,
      addressPlace: addressPlace?.address == address ? addressPlace : null,
    );
    result.when(
      success: (stats) {
        emit(
          state.copyWith(
            updateLocationSettingsState: const ProcessState.success(true),
          ),
        );
        getProfileDetails(true);
      },
      failure: (error) {
        emit(
          state.copyWith(
            updateLocationSettingsState: ProcessState.error(error),
          ),
        );
      },
    );
  }

  Future<void> updateAvailability({
    required bool isAvailable,
  }) async {
    emit(
      state.copyWith(
        updateAvailabilityState: const ProcessState.loading(),
      ),
    );

    final result = await _profileRepository.updateAvailability(
      isAvailable: isAvailable,
    );
    await result.when(
      success: (stats) async {
        emit(
          state.copyWith(
            updateAvailabilityState: const ProcessState.success(true),
          ),
        );
        await getProfileDetails(true);
      },
      failure: (error) async {
        emit(
          state.copyWith(updateAvailabilityState: ProcessState.error(error)),
        );
        // The backend refused: re-read what it actually stored (the toggle
        // and the account status show that, never the requested value).
        await getProfileDetails(true);
      },
    );
  }

  Future<void> pickAndUploadAvatar() async {
    final imagePath = await _pickImage();
    if (imagePath == null) return;
    await uploadAvatar(imagePath);
  }

  /// Uploads [imagePath] as the profile picture. Reports success only after
  /// the backend accepted it and the refreshed profile has been loaded.
  Future<void> uploadAvatar(String imagePath) async {
    emit(state.copyWith(updateAvatarState: const ProcessState.loading()));
    unawaited(_toast('Uploading...'));
    final response = await _profileRepository.updateAvatar(imagePath);
    await response.when(
      success: (data) async {
        // Success only once the refreshed profile (checklist, percentage,
        // status) from the backend is in.
        await getProfileDetails(true);
        emit(
          state.copyWith(
            updateAvatarState: const ProcessState.success(true),
          ),
        );
      },
      failure: (error) async {
        emit(
          state.copyWith(
            updateAvatarState: ProcessState.error(
              DomainError.from(error, fallback: 'Upload failed').message,
            ),
          ),
        );
      },
    );
  }

  Future<void> pickAndUploadBanner() async {
    final imagePath = await _pickImage();
    if (imagePath == null) return;
    await uploadBanner(imagePath);
  }

  /// Uploads [imagePath] as the profile banner (see [uploadAvatar]).
  Future<void> uploadBanner(String imagePath) async {
    emit(state.copyWith(updateBannerState: const ProcessState.loading()));
    unawaited(_toast('Uploading...'));
    final response = await _profileRepository.updateBanner(imagePath);
    await response.when(
      success: (data) async {
        await getProfileDetails(true);
        emit(
          state.copyWith(
            updateBannerState: const ProcessState.success(true),
          ),
        );
      },
      failure: (error) async {
        emit(
          state.copyWith(
            updateBannerState: ProcessState.error(
              DomainError.from(error, fallback: 'Upload failed').message,
            ),
          ),
        );
      },
    );
  }

  /// Toasts need the platform plugin; a failure to show one never fails an
  /// upload (and keeps the cubit usable in tests).
  Future<void> _toast(String msg) async {
    try {
      await Fluttertoast.showToast(msg: msg);
    } catch (_) {}
  }

  Future<String?> _pickImage() => pickProfilePhoto();

  Future<void> updateLocationConsent({required bool consentGiven}) async {
    await _profileRepository.updateLocationConsent(consentGiven);
  }

  Future<void> updateUserPosition({
    required double latitude,
    required double longitude,
    required double accuracy,
  }) async {
    await _profileRepository.updateUserLocation(
      latitude: latitude,
      longitude: longitude,
      accuracy: accuracy,
    );
  }

  /// Sends a request to close the account and erase personal data (never a deletion).
  Future<void> requestAccountClosure() async {
    emit(state.copyWith(deleteAccountState: const ProcessState.loading()));

    final result = await _profileRepository.requestAccountClosure();
    result.when(
      success: (data) {
        emit(
          state.copyWith(
            deleteAccountState: const ProcessState.success(true),
          ),
        );
      },
      failure: (error) {
        emit(
          state.copyWith(deleteAccountState: ProcessState.error(error)),
        );
      },
    );
  }

  void onLogout() {
    emit(const SellerProfileMgtState.initial());
  }
}
