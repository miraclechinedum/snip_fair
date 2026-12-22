import 'package:snip_fair/core/errors/domain_error.dart';
import 'package:snip_fair/core/errors/exception/remote_exception.dart';
import 'dart:async';

import 'package:bloc/bloc.dart';
import 'package:equatable/equatable.dart';
import 'package:fluttertoast/fluttertoast.dart';
import 'package:injectable/injectable.dart';
import 'package:snip_fair/core/data/repositories/appointment_repository.dart';
import 'package:snip_fair/core/domain/entities/seller_details/seller_details.dart';
import 'package:snip_fair/core/domain/entities/seller_portfolio_list/seller_portfolio_list.dart';
import 'package:snip_fair/core/network/api_result.dart';
import 'package:snip_fair/core/services/analytics_service.dart';
import 'package:snip_fair/core/utils/base/process_state.dart';
import 'package:snip_fair/features/stylists/stylist_profile/stylist_profile_display.dart';

part 'stylist_seller_details_state.dart';

@Injectable()
class StylistSellerDetailsCubit extends Cubit<StylistSellerDetailsState> {
  StylistSellerDetailsCubit(this._appointmentRepository)
      : super(StylistSellerDetailsState.initial());

  final AppointmentRepository _appointmentRepository;

  /// The stylist being shown (their user id), for [retry].
  String? _stylistId;

  /// Loads the complete public profile, whichever screen opened it: Explore
  /// passes the listed [seller], Appointments the appointment's stylist [id].
  /// Both resolve to the stylist's user id and the same request.
  void init({String? id, SellerDetails? seller}) {
    final stylistId = resolveStylistId(id: id, seller: seller);
    if (stylistId == null) {
      // Nothing to load: say so instead of showing an empty profile.
      emit(
        state.copyWith(
          sellerDetails: ProcessState.error(RemoteException.httpError(404)),
        ),
      );
      return;
    }
    _stylistId = stylistId;
    unawaited(_getSellerProfileById(stylistId));
  }

  /// Loads the profile again after an error.
  Future<void> retry() async {
    final stylistId = _stylistId;
    if (stylistId != null) await _getSellerProfileById(stylistId);
  }

  /// The stylist's user id: an explicit [id] first, else the [seller]'s id.
  static String? resolveStylistId({String? id, SellerDetails? seller}) {
    final explicit = id?.trim();
    if (explicit != null && explicit.isNotEmpty && explicit != 'null') {
      return explicit;
    }
    return seller?.id?.toString();
  }

  /// The backend answers 404 for a stylist without a public profile (not
  /// approved, inactive or closed account, or blocked): not a retryable error.
  static bool isProfileUnavailable(Object? error) =>
      error is RemoteException && error.statusCode == 404;

  Future<void> _getSellerProfileById(String id) async {
    emit(state.copyWith(sellerDetails: const ProcessState.loading()));
    final response = await _appointmentRepository.customerFetchStylistById(id);
    if (isClosed) return;
    response.when(
      success: (data) {
        emit(state.copyWith(sellerDetails: ProcessState.success(data)));
        unawaited(
          AnalyticsService.instance.logViewStylist(
            stylistId: data.id?.toString() ?? id,
            stylistName: data.name,
            price: data.maxPrice,
          ),
        );
        // A historical profile has no services or portfolio to show.
        if (!StylistProfileDisplay.isHistorical(data)) _getPortfolios();
      },
      failure: (error) {
        emit(state.copyWith(sellerDetails: ProcessState.error(error)));
      },
    );
  }

  Future<void> _getPortfolios() async {
    emit(state.copyWith(sellePortfolio: const ProcessState.loading()));
    final stylistId = state.sellerDetails.data?.id;
    final response = await _appointmentRepository.customerFetchPortfolioList(
      stylistId: stylistId?.toString(),
    );
    if (isClosed) return;
    response.when(
      success: (data) {
        emit(state.copyWith(sellePortfolio: ProcessState.success(data)));
      },
      failure: (error) {
        emit(state.copyWith(sellePortfolio: ProcessState.error(error)));
      },
    );
  }

  Future<bool> likeStylist(String stylistId) async {
    Fluttertoast.showToast(msg: 'Liking stylist...');
    final response = await _appointmentRepository.toggleLike(
      type: 'profile',
      typeId: stylistId,
    );
    if (isClosed) return false;
    return response.when(
      success: (data) {
        // Optionally handle success state if needed
        Fluttertoast.showToast(msg: data.message ?? 'Action successful');
        return true;
      },
      failure: (error) {
        // Optionally handle error state if needed
        Fluttertoast.showToast(
          msg: DomainError.from(error, fallback: 'Action failed').message,
        );
        return false;
      },
    );
  }
}
