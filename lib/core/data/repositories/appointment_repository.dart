import 'package:injectable/injectable.dart';
import 'package:snip_fair/core/domain/entities/customer_reviews/customer_reviews.dart';
import 'package:snip_fair/features/appointments/update_create_appointment/data/booking_attempt.dart';
import 'package:snip_fair/core/domain/entities/appointment_lifecycle/appointment_lifecycle.dart';
import 'package:snip_fair/core/network/api_result.dart';
import 'package:snip_fair/core/domain/entities/tip/tip_response.dart';
import 'package:snip_fair/core/data/models/remote/simple_response.dart';
import 'package:snip_fair/core/domain/entities/apointment/appointment.dart';
import 'package:snip_fair/core/domain/entities/stylist_list/stylist_list.dart';
import 'package:snip_fair/core/domain/entities/apointment/appointment_list.dart';
import 'package:snip_fair/core/domain/entities/like_response/like_response.dart';
import 'package:snip_fair/core/domain/entities/work_category/work_category.dart';
import 'package:snip_fair/core/domain/entities/seller_details/seller_details.dart';
import 'package:snip_fair/core/domain/entities/seller_portfolio_list/seller_portfolio.dart';
import 'package:snip_fair/core/data/datasources/remote/snip_fair_backend_remote_source.dart';
import 'package:snip_fair/core/domain/entities/checkout_payment/checkout_payment_data.dart';
import 'package:snip_fair/core/domain/entities/checkout_payment/payment_reconciliation.dart';
import 'package:snip_fair/core/domain/entities/seller_portfolio_list/seller_portfolio_list.dart';
import 'package:snip_fair/core/domain/entities/customer_appointment_list/customer_appointment.dart';
import 'package:snip_fair/core/domain/entities/customer_appointment_list/customer_appointment_list.dart';

abstract class AppointmentRepository {
  Future<ApiResult<StylistAppointmentList>> getStylistAppointments({
    String? query,
    String? categoryId,
    String? page,
    int? perPage,
    String? customerId,
    String? portfolioId,
    String? status,
    String? sort,
  });

  Future<ApiResult<StylistAppointment>> getStylistAppointmentById(String id);

  Future<ApiResult<SimpleResponse>> updateStylistAppointment(
    String id, {
    required String verdict,
    String? code,
  });

  Future<ApiResult<StylistList>> customerFetchStylists({
    String? query,
    String? categoryId,
    String? page,
    String? perPage,
    String? sort,
    bool? favourite,
    bool? topRated,
    bool? online,
    bool? highestRated,
    bool? lowestPrice,
    String? minPrice,
    String? maxPrice,
  });

  Future<ApiResult<SellerDetails>> customerFetchStylistById(String id);

  Future<ApiResult<SellerPortfolioList>> customerFetchPortfolioList({
    String? query,
    String? categoryId,
    String? stylistId,
    String? page,
    String? perPage,
    String? sort,
    bool? favourite,
    bool? topRated,
    bool? online,
    bool? highestRated,
    bool? lowestPrice,
    String? minPrice,
    String? maxPrice,
  });

  Future<ApiResult<SellerPortfolio>> customerFetchPortfolioById({
    String? id,
  });

  Future<ApiResult<LikeResponse>> toggleLike({
    required String type,
    required String typeId,
  });

  Future<ApiResult<List<WorkCategory>>> fetchWorkCategories();

  /// [idempotencyKey]: the booking attempt's `Idempotency-Key` (see
  /// `BookingAttempt`); a resend with the same key and details replays the
  /// original answer instead of booking again.
  Future<ApiResult<CustomerAppointment>> createAppointment({
    required String portfolioId,
    required String date,
    required String time,
    String? note,
    String? address,
    String? idempotencyKey,
  });

  /// [idempotencyKey]: the booking attempt's `Idempotency-Key` (see
  /// `BookingAttempt`); a resend with the same key and details replays the
  /// original answer instead of booking again.
  Future<ApiResult<CheckoutPaymentData>> createAppointmentWithCard({
    required String portfolioId,
    required String date,
    required String time,
    String? note,
    String? address,
    String? idempotencyKey,
  });

  /// `GET /customer/appointment/book/attempts/{key}`: what the server knows
  /// of the signed-in customer's booking sent with [idempotencyKey] (see
  /// [BookingAttemptStatus]). Read-only.
  Future<ApiResult<BookingAttemptStatus>> bookingAttemptStatus(
    String idempotencyKey,
  );

  /// `POST /customer/appointment/{id}/payment/card`: a new card payment
  /// attempt for the SAME unpaid booking, allowed only once Peach confirmed
  /// its earlier attempt cancelled or failed (never creates a booking).
  Future<ApiResult<CheckoutPaymentData>> retryAppointmentCardPayment(
    String appointmentId,
  );

  Future<ApiResult<PaymentReconciliation>> reconcilePeachPayment(
    String depositId,
  );

  Future<ApiResult<SimpleResponse>> updateCustomerAppointment(
    String id, {
    required String verdict,
  });

  Future<ApiResult<SimpleResponse>> disputeCustomerAppointment(
    String id, {
    required String comment,
    required List<String> images,
  });

  Future<ApiResult<SimpleResponse>> submitAppointmentProof(
    String id, {
    required String comment,
    required List<String> images,
  });

  Future<ApiResult<SimpleResponse>> disputeStylistAppointment(
    String id, {
    required String comment,
    required List<String> images,
  });

  /// Two-way reviews (stylist): the customer of THIS booking, and reviewing
  /// them after a completed booking.
  Future<ApiResult<StylistCustomerProfile>> getStylistCustomerProfile(
    String appointmentId, {
    int page = 1,
  });
  Future<ApiResult<SimpleResponse>> reviewCustomerAsStylist(
    String appointmentId,
    StylistCustomerReviewInput input,
  );

  /// Two-way reviews (customer): my two collections, kept apart.
  Future<ApiResult<ReceivedCustomerReviews>> getMyReceivedReviews({
    int page = 1,
  });
  Future<ApiResult<WrittenStylistReviewPage>> getMyWrittenReviews({
    int page = 1,
  });
  Future<ApiResult<SimpleResponse>> reportReceivedReview(
    int reviewId, {
    required String reason,
    String? details,
  });

  /// Two-way reviews (stylist): reviews customers wrote about me (published
  /// only), and reporting one to Snipfair.
  Future<ApiResult<CustomerReviewPage>> getStylistReceivedReviews({
    int page = 1,
  });
  Future<ApiResult<SimpleResponse>> reportStylistReview(
    int reviewId, {
    required String reason,
    String? details,
  });

  Future<ApiResult<SimpleResponse>> reviewCustomerAppointment(
    String id, {
    required int rating,
    String? comment,
  });

  Future<ApiResult<CustomerAppointment>> getCustomerAppointmentById(
    String appointmentId,
  );

  Future<ApiResult<CustomerAppointmentList>> getCustomerAppointments({
    String? page,
    String? perPage,
  });

  /// `POST /customer/appointment/{id}/tip`. [paymentMethod] is `wallet`
  /// (the tip is sent at once) or `card` (a checkout is started; the outcome
  /// comes from [reconcilePeachPayment]).
  Future<ApiResult<TipResponse>> tipCustomerAppointment(
    String id, {
    required double amount,
    String paymentMethod = 'wallet',
  });

  // -------------------------------------------------------------------------
  // Lifecycle v2 (SAFETY_ARCHITECTURE.md §4)
  // -------------------------------------------------------------------------

  /// `POST /customer/appointment/{id}/meetup-code` → the 6-digit code,
  /// returned in plaintext exactly once. Never log it.
  Future<ApiResult<MeetupCode>> issueMeetupCode(String appointmentId);

  /// `POST /customer/appointment/{id}/meetup/confirm` (idempotent).
  Future<ApiResult<CustomerAppointment?>> confirmMeetup(String appointmentId);

  /// `POST /customer/appointment/{id}/completion/confirm` (idempotent).
  Future<ApiResult<CustomerAppointment?>> confirmCompletion(
    String appointmentId,
  );

  /// `POST /customer/appointment/{id}/completion/report-issue` with
  /// `{type: service_issue|safety_concern, description}`.
  Future<ApiResult<IssueReportResult>> reportCompletionIssue(
    String appointmentId, {
    required String type,
    required String description,
  });

  /// `PATCH /customer/appointment/{id}` with `{verdict: reschedule,
  /// new_date: Y-m-d, new_time: "g:i A"}` (204).
  Future<ApiResult<SimpleResponse>> requestReschedule(
    String appointmentId, {
    required String newDate,
    required String newTime,
  });

  /// `POST /stylist/appointment/{id}/meetup/verify` with `{code}`.
  Future<ApiResult<StylistAppointment?>> verifyMeetupCode(
    String appointmentId, {
    required String code,
  });

  /// `POST /stylist/appointment/{id}/completion/request`.
  Future<ApiResult<StylistAppointment?>> requestCompletion(
    String appointmentId,
  );

  /// `POST /stylist/appointment/{id}/reschedule/respond` with
  /// `{decision: accept|decline}`.
  Future<ApiResult<StylistAppointment?>> respondReschedule(
    String appointmentId, {
    required bool accept,
  });
}

@Injectable(as: AppointmentRepository)
class AppointmentRepoImpl implements AppointmentRepository {
  AppointmentRepoImpl(this._remoteSource);

  final SnipFairBackendRemoteSource _remoteSource;
  @override
  Future<ApiResult<StylistAppointment>> getStylistAppointmentById(String id) =>
      _remoteSource.getStylistAppointmentById(id);

  @override
  Future<ApiResult<StylistAppointmentList>> getStylistAppointments({
    String? query,
    String? categoryId,
    String? page,
    int? perPage,
    String? customerId,
    String? portfolioId,
    String? status,
    String? sort,
  }) =>
      _remoteSource.getStylistAppointments(
        query: query,
        categoryId: categoryId,
        page: page,
        perPage: perPage,
        customerId: customerId,
        portfolioId: portfolioId,
        status: status,
        sort: sort,
      );

  @override
  Future<ApiResult<SimpleResponse>> updateStylistAppointment(
    String id, {
    required String verdict,
    String? code,
  }) =>
      _remoteSource.updateStylistAppointment(id, verdict: verdict, code: code);

  @override
  Future<ApiResult<SellerDetails>> customerFetchStylistById(String id) =>
      _remoteSource.customerFetchStylistById(id);

  @override
  Future<ApiResult<StylistList>> customerFetchStylists({
    String? query,
    String? categoryId,
    String? page,
    String? perPage,
    String? sort,
    bool? favourite,
    bool? topRated,
    bool? online,
    bool? highestRated,
    bool? lowestPrice,
    String? minPrice,
    String? maxPrice,
  }) =>
      _remoteSource.customerFetchStylists(
        query: query,
        categoryId: categoryId,
        page: page,
        perPage: perPage,
        sort: sort,
        favourite: favourite,
        topRated: topRated,
        online: online,
        highestRated: highestRated,
        lowestPrice: lowestPrice,
        minPrice: minPrice,
        maxPrice: maxPrice,
      );

  @override
  Future<ApiResult<SellerPortfolioList>> customerFetchPortfolioList({
    String? query,
    String? categoryId,
    String? stylistId,
    String? page,
    String? perPage,
    String? sort,
    bool? favourite,
    bool? topRated,
    bool? online,
    bool? highestRated,
    bool? lowestPrice,
    String? minPrice,
    String? maxPrice,
  }) =>
      _remoteSource.customerFetchPortfolioList(
        query: query,
        categoryId: categoryId,
        stylistId: stylistId,
        page: page,
        perPage: perPage,
        sort: sort,
        favourite: favourite,
        topRated: topRated,
        online: online,
        highestRated: highestRated,
        lowestPrice: lowestPrice,
        minPrice: minPrice,
        maxPrice: maxPrice,
      );

  @override
  Future<ApiResult<LikeResponse>> toggleLike({
    required String type,
    required String typeId,
  }) =>
      _remoteSource.toggleLike(type: type, typeId: typeId);

  @override
  Future<ApiResult<List<WorkCategory>>> fetchWorkCategories() =>
      _remoteSource.fetchWorkCategories();

  @override
  Future<ApiResult<SellerPortfolio>> customerFetchPortfolioById({String? id}) =>
      _remoteSource.customerFetchPortfolioById(id: id);

  @override
  Future<ApiResult<CustomerAppointment>> createAppointment({
    required String portfolioId,
    required String date,
    required String time,
    String? note,
    String? address,
    String? idempotencyKey,
  }) =>
      _remoteSource.createAppointment(
        portfolioId: portfolioId,
        date: date,
        time: time,
        note: note,
        address: address,
        idempotencyKey: idempotencyKey,
      );

  @override
  Future<ApiResult<CheckoutPaymentData>> createAppointmentWithCard({
    required String portfolioId,
    required String date,
    required String time,
    String? note,
    String? address,
    String? idempotencyKey,
  }) =>
      _remoteSource.createAppointmentWithCard(
        portfolioId: portfolioId,
        date: date,
        time: time,
        note: note,
        address: address,
        idempotencyKey: idempotencyKey,
      );

  @override
  Future<ApiResult<BookingAttemptStatus>> bookingAttemptStatus(
    String idempotencyKey,
  ) =>
      _remoteSource.bookingAttemptStatus(idempotencyKey);

  @override
  Future<ApiResult<CheckoutPaymentData>> retryAppointmentCardPayment(
    String appointmentId,
  ) =>
      _remoteSource.retryAppointmentCardPayment(appointmentId);

  @override
  Future<ApiResult<PaymentReconciliation>> reconcilePeachPayment(
    String depositId,
  ) =>
      _remoteSource.reconcilePeachPayment(depositId);

  @override
  Future<ApiResult<CustomerAppointment>> getCustomerAppointmentById(
    String appointmentId,
  ) =>
      _remoteSource.getCustomerAppointmentById(appointmentId);

  @override
  Future<ApiResult<CustomerAppointmentList>> getCustomerAppointments({
    String? page,
    String? perPage,
  }) =>
      _remoteSource.getCustomerAppointments(
        page: page,
        perPage: perPage,
      );

  @override
  Future<ApiResult<SimpleResponse>> disputeCustomerAppointment(
    String id, {
    required String comment,
    required List<String> images,
  }) =>
      _remoteSource.disputeCustomerAppointment(
        id,
        comment: comment,
        images: images,
      );

  @override
  Future<ApiResult<StylistCustomerProfile>> getStylistCustomerProfile(
    String appointmentId, {
    int page = 1,
  }) =>
      _remoteSource.getStylistCustomerProfile(appointmentId, page: page);

  @override
  Future<ApiResult<SimpleResponse>> reviewCustomerAsStylist(
    String appointmentId,
    StylistCustomerReviewInput input,
  ) =>
      _remoteSource.reviewCustomerAsStylist(appointmentId, input);

  @override
  Future<ApiResult<ReceivedCustomerReviews>> getMyReceivedReviews({
    int page = 1,
  }) =>
      _remoteSource.getMyReceivedReviews(page: page);

  @override
  Future<ApiResult<WrittenStylistReviewPage>> getMyWrittenReviews({
    int page = 1,
  }) =>
      _remoteSource.getMyWrittenReviews(page: page);

  @override
  Future<ApiResult<SimpleResponse>> reportReceivedReview(
    int reviewId, {
    required String reason,
    String? details,
  }) =>
      _remoteSource.reportReceivedReview(
        reviewId,
        reason: reason,
        details: details,
      );

  @override
  Future<ApiResult<CustomerReviewPage>> getStylistReceivedReviews({
    int page = 1,
  }) =>
      _remoteSource.getStylistReceivedReviews(page: page);

  @override
  Future<ApiResult<SimpleResponse>> reportStylistReview(
    int reviewId, {
    required String reason,
    String? details,
  }) =>
      _remoteSource.reportStylistReview(
        reviewId,
        reason: reason,
        details: details,
      );

  @override
  Future<ApiResult<SimpleResponse>> reviewCustomerAppointment(
    String id, {
    required int rating,
    String? comment,
  }) =>
      _remoteSource.reviewCustomerAppointment(
        id,
        rating: rating,
        comment: comment,
      );

  @override
  Future<ApiResult<SimpleResponse>> updateCustomerAppointment(
    String id, {
    required String verdict,
  }) =>
      _remoteSource.updateCustomerAppointment(id, verdict: verdict);

  @override
  Future<ApiResult<SimpleResponse>> disputeStylistAppointment(
    String id, {
    required String comment,
    required List<String> images,
  }) =>
      _remoteSource.disputeStylistAppointment(
        id,
        comment: comment,
        images: images,
      );

  @override
  Future<ApiResult<SimpleResponse>> submitAppointmentProof(
    String id, {
    required String comment,
    required List<String> images,
  }) =>
      _remoteSource.submitAppointmentProof(
        id,
        comment: comment,
        images: images,
      );

  @override
  Future<ApiResult<TipResponse>> tipCustomerAppointment(
    String id, {
    required double amount,
    String paymentMethod = 'wallet',
  }) =>
      _remoteSource.tipCustomerAppointment(
        id,
        amount: amount,
        paymentMethod: paymentMethod,
      );

  @override
  Future<ApiResult<MeetupCode>> issueMeetupCode(String appointmentId) =>
      _remoteSource.issueMeetupCode(appointmentId);

  @override
  Future<ApiResult<CustomerAppointment?>> confirmMeetup(
    String appointmentId,
  ) =>
      _remoteSource.confirmMeetup(appointmentId);

  @override
  Future<ApiResult<CustomerAppointment?>> confirmCompletion(
    String appointmentId,
  ) =>
      _remoteSource.confirmCompletion(appointmentId);

  @override
  Future<ApiResult<IssueReportResult>> reportCompletionIssue(
    String appointmentId, {
    required String type,
    required String description,
  }) =>
      _remoteSource.reportCompletionIssue(
        appointmentId,
        type: type,
        description: description,
      );

  @override
  Future<ApiResult<SimpleResponse>> requestReschedule(
    String appointmentId, {
    required String newDate,
    required String newTime,
  }) =>
      _remoteSource.requestReschedule(
        appointmentId,
        newDate: newDate,
        newTime: newTime,
      );

  @override
  Future<ApiResult<StylistAppointment?>> verifyMeetupCode(
    String appointmentId, {
    required String code,
  }) =>
      _remoteSource.verifyMeetupCode(appointmentId, code: code);

  @override
  Future<ApiResult<StylistAppointment?>> requestCompletion(
    String appointmentId,
  ) =>
      _remoteSource.requestCompletion(appointmentId);

  @override
  Future<ApiResult<StylistAppointment?>> respondReschedule(
    String appointmentId, {
    required bool accept,
  }) =>
      _remoteSource.respondReschedule(appointmentId, accept: accept);
}
