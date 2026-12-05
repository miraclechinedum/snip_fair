import 'dart:async';

import 'package:bloc/bloc.dart';
import 'package:equatable/equatable.dart';
import 'package:injectable/injectable.dart';
import 'package:snip_fair/core/data/repositories/profile_repository.dart';
import 'package:snip_fair/core/domain/entities/identity_verification/identity_verification.dart';
import 'package:snip_fair/core/errors/domain_error.dart';
import 'package:snip_fair/core/network/api_result.dart';
import 'package:snip_fair/core/services/app_refresh_bus.dart';
import 'package:snip_fair/core/utils/base/process_state.dart';

part 'identity_verification_state.dart';

/// Identity verification for the signed-in user (either role):
/// `GET /user/identity-verification` and
/// `POST /user/identity-verification/sessions`.
///
/// Refreshes itself on the `profile` refresh topic, which an `identity`
/// push publishes (see push_contract.dart).
@Injectable()
class IdentityVerificationCubit extends Cubit<IdentityVerificationState> {
  IdentityVerificationCubit(
    this._repository, {
    AppRefreshBus? refreshBus,
  })  : _bus = refreshBus ?? registeredRefreshBus,
        super(const IdentityVerificationState()) {
    _refresh = CoalescedRefresh(() => load(silent: true));
    _sub = _bus?.on(const {RefreshKind.profile}).listen((_) {
      if (!isClosed) _refresh.request();
    });
  }

  final ProfileRepository _repository;
  final AppRefreshBus? _bus;
  late final CoalescedRefresh _refresh;
  StreamSubscription<RefreshTopic>? _sub;

  @override
  Future<void> close() async {
    await _sub?.cancel();
    _refresh.dispose();
    return super.close();
  }

  Future<void> load({bool silent = false}) async {
    if (!silent) {
      emit(state.copyWith(status: ProcessState.loading(state.status.data)));
    }
    final result = await _repository.getIdentityVerification();
    if (isClosed) return;
    switch (result) {
      case Success(:final data):
        emit(state.copyWith(status: ProcessState.success(data)));
      case Failure(:final error):
        // A failed background refresh keeps what is on screen.
        if (silent && state.status.hasSuccess) return;
        emit(
          state.copyWith(
            status: ProcessState.error(
              DomainError.from(
                error,
                fallback: "We couldn't load your verification status.",
              ),
              state.status.data,
            ),
          ),
        );
    }
  }

  /// Starts a verification session after explicit consent. Returns the
  /// session on success; null otherwise (see [IdentityVerificationState]).
  Future<IdentityVerificationSession?> startSession({
    required bool consented,
  }) async {
    if (!consented || state.starting) return null;
    final version = state.status.data?.consentVersion;
    if (version == null || version.isEmpty) {
      emit(
        state.copyWith(
          startError: const DomainError(
            kind: DomainErrorKind.other,
            message: "We couldn't load the consent details. Please go back "
                'and try again.',
          ),
          startRevision: state.startRevision + 1,
        ),
      );
      return null;
    }
    emit(state.copyWith(starting: true, clearStartError: true));
    final result =
        await _repository.startIdentityVerification(consentVersion: version);
    if (isClosed) return null;
    switch (result) {
      case Success(:final data):
        emit(
          state.copyWith(
            starting: false,
            session: data,
            startRevision: state.startRevision + 1,
          ),
        );
        _bus?.publish(const RefreshTopic.profile());
        return data;
      case Failure(:final error):
        final mapped = DomainError.from(
          error,
          fallback: "We couldn't start verification. Please try again.",
        );
        // Already verified / already in progress: not an error, the status
        // says it. 422 (stale consent_version): fetch the current one.
        final showStatusInstead =
            mapped.kind == DomainErrorKind.identityAlreadyVerified ||
                mapped.kind == DomainErrorKind.identityVerificationInProgress;
        emit(
          state.copyWith(
            starting: false,
            startError: showStatusInstead ? null : mapped,
            clearStartError: showStatusInstead,
            startRevision: state.startRevision + 1,
          ),
        );
        if (showStatusInstead || mapped.statusCode == 422) {
          await load(silent: true);
        }
        return null;
    }
  }
}
