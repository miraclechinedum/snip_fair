import 'package:bloc/bloc.dart';
import 'package:equatable/equatable.dart';
import 'package:snip_fair/core/data/repositories/appointment_repository.dart';
import 'package:snip_fair/core/domain/entities/customer_reviews/customer_reviews.dart';
import 'package:snip_fair/core/errors/domain_error.dart';
import 'package:snip_fair/core/network/api_result.dart';

enum CustomerProfileStatus { loading, loaded, error }

class StylistCustomerProfileState extends Equatable {
  const StylistCustomerProfileState({
    this.status = CustomerProfileStatus.loading,
    this.profile,
    this.reviews = const [],
    this.hasMore = false,
    this.page = 1,
    this.loadingMore = false,
    this.error,
  });

  final CustomerProfileStatus status;
  final StylistCustomerProfile? profile;

  /// Every page loaded so far (reviews ABOUT the customer only).
  final List<CustomerReviewItem> reviews;
  final bool hasMore;
  final int page;
  final bool loadingMore;
  final String? error;

  StylistCustomerProfileState copyWith({
    CustomerProfileStatus? status,
    StylistCustomerProfile? profile,
    List<CustomerReviewItem>? reviews,
    bool? hasMore,
    int? page,
    bool? loadingMore,
    String? error,
    bool clearError = false,
  }) =>
      StylistCustomerProfileState(
        status: status ?? this.status,
        profile: profile ?? this.profile,
        reviews: reviews ?? this.reviews,
        hasMore: hasMore ?? this.hasMore,
        page: page ?? this.page,
        loadingMore: loadingMore ?? this.loadingMore,
        error: clearError ? null : error ?? this.error,
      );

  @override
  List<Object?> get props =>
      [status, profile, reviews, hasMore, page, loadingMore, error];
}

/// Loads the customer of ONE booking for its stylist. The backend decides who
/// may see what; nothing is filtered or added here.
class StylistCustomerProfileCubit extends Cubit<StylistCustomerProfileState> {
  StylistCustomerProfileCubit(this._repository, this.appointmentId)
      : super(const StylistCustomerProfileState());

  final AppointmentRepository _repository;
  final String appointmentId;

  Future<void> load() async {
    emit(
      state.copyWith(status: CustomerProfileStatus.loading, clearError: true),
    );
    final result = await _repository.getStylistCustomerProfile(appointmentId);
    if (isClosed) return;
    result.when(
      success: (profile) => emit(
        StylistCustomerProfileState(
          status: CustomerProfileStatus.loaded,
          profile: profile,
          reviews: profile.reviews.items,
          hasMore: profile.reviews.hasMore,
          page: profile.reviews.page,
        ),
      ),
      failure: (error) => emit(
        state.copyWith(
          status: CustomerProfileStatus.error,
          error: DomainError.from(
            error,
            fallback: "We couldn't load this customer's profile.",
          ).message,
        ),
      ),
    );
  }

  Future<void> loadMore() async {
    if (!state.hasMore || state.loadingMore) return;
    emit(state.copyWith(loadingMore: true));
    final result = await _repository.getStylistCustomerProfile(
      appointmentId,
      page: state.page + 1,
    );
    if (isClosed) return;
    result.when(
      success: (profile) => emit(
        state.copyWith(
          reviews: [...state.reviews, ...profile.reviews.items],
          hasMore: profile.reviews.hasMore,
          page: profile.reviews.page,
          loadingMore: false,
        ),
      ),
      failure: (_) => emit(state.copyWith(loadingMore: false)),
    );
  }
}
