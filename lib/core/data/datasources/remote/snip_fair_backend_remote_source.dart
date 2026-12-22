import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:injectable/injectable.dart';
import 'package:snip_fair/core/domain/entities/customer_reviews/customer_reviews.dart';
import 'package:snip_fair/features/appointments/update_create_appointment/data/booking_attempt.dart';
import 'package:snip_fair/core/domain/entities/geo_place.dart';
import 'package:snip_fair/core/di/injector.dart';
import 'package:snip_fair/core/utils/utils.dart';
import 'package:snip_fair/core/network/api_result.dart';
import 'package:snip_fair/core/network/http_service.dart';
import 'package:snip_fair/core/network/session_expiry.dart';
import 'package:snip_fair/core/domain/entities/bank/bank.dart';
import 'package:snip_fair/core/domain/entities/user/user.dart';
import 'package:snip_fair/core/domain/params/login_params.dart';
import 'package:snip_fair/core/domain/params/register_params.dart';
import 'package:snip_fair/core/domain/params/schedule_params.dart';
import 'package:snip_fair/core/domain/entities/tip/tip_response.dart';
import 'package:snip_fair/core/data/models/remote/login_response.dart';
import 'package:snip_fair/core/data/models/remote/simple_response.dart';
import 'package:snip_fair/core/domain/entities/work_list/work_item.dart';
import 'package:snip_fair/core/domain/entities/work_list/work_list.dart';
import 'package:snip_fair/core/data/models/remote/platform_settings.dart';
import 'package:snip_fair/core/data/repositories/profile_repository.dart';
import 'package:snip_fair/core/domain/entities/apointment/appointment.dart';
import 'package:snip_fair/core/domain/entities/appointment_lifecycle/appointment_lifecycle.dart';
import 'package:snip_fair/core/domain/entities/face_verification/face_verification.dart';
import 'package:snip_fair/core/domain/entities/identity_verification/identity_verification.dart';
import 'package:snip_fair/core/data/repositories/appointment_repository.dart';
import 'package:snip_fair/core/domain/entities/dispute_list/dispute_list.dart';
import 'package:snip_fair/core/domain/entities/stylist_list/stylist_list.dart';
import 'package:snip_fair/core/data/datasources/remote/base_remote_source.dart';
import 'package:snip_fair/core/data/repositories/authentication_repository.dart';
import 'package:snip_fair/core/domain/entities/apointment/appointment_list.dart';
import 'package:snip_fair/core/domain/entities/like_response/like_response.dart';
import 'package:snip_fair/core/domain/entities/stylist_stats/stylist_stats.dart';
import 'package:snip_fair/core/domain/entities/work_category/work_category.dart';
import 'package:snip_fair/core/domain/entities/customer_stats/customer_stats.dart';
import 'package:snip_fair/core/domain/entities/payment_method/payment_method.dart';
import 'package:snip_fair/core/domain/entities/seller_details/seller_details.dart';
import 'package:snip_fair/core/domain/entities/stylist_profile_details/social.dart';
import 'package:snip_fair/core/domain/entities/customer_wallet/customer_wallet.dart';
import 'package:snip_fair/core/domain/entities/payment_request/payment_request.dart';
import 'package:snip_fair/core/domain/entities/payment_request/payment_request_card_payment.dart';
import 'package:snip_fair/core/domain/entities/payment_request/payment_request_pay_result.dart';
import 'package:snip_fair/core/utils/peach_payment_log.dart';
import 'package:snip_fair/core/domain/entities/stylist_earnings/stylist_earnings.dart';
import 'package:snip_fair/core/domain/entities/stylist_escrow/escrow_breakdown.dart';
import 'package:snip_fair/core/domain/entities/stylist_settings/stylist_settings.dart';
import 'package:snip_fair/core/domain/entities/withdrawal/withdrawal_lookup.dart';
import 'package:snip_fair/core/domain/entities/withdrawal/withdrawal_submission.dart';
import 'package:snip_fair/core/domain/entities/chat_message_list/chat_message_list.dart';
import 'package:snip_fair/core/domain/entities/customer_profile_details/preferences.dart';
import 'package:snip_fair/core/domain/entities/notifications_list/notifications_list.dart';
import 'package:snip_fair/core/domain/entities/customer_profile_details/notifications.dart';
import 'package:snip_fair/core/domain/entities/seller_portfolio_list/seller_portfolio.dart';
import 'package:snip_fair/core/domain/entities/chat_conversations_list/chat_conversation.dart';
import 'package:snip_fair/core/domain/entities/checkout_payment/checkout_payment_data.dart';
import 'package:snip_fair/core/domain/entities/checkout_payment/payment_reconciliation.dart';
import 'package:snip_fair/core/domain/entities/availability_schedule/availability_schedule.dart';
import 'package:snip_fair/core/domain/entities/seller_portfolio_list/seller_portfolio_list.dart';
import 'package:snip_fair/core/domain/entities/customer_appointment_list/customer_appointment.dart';
import 'package:snip_fair/core/domain/entities/stylist_profile_details/stylist_profile_details.dart';
import 'package:snip_fair/core/domain/entities/customer_profile_details/customer_profile_details.dart';
import 'package:snip_fair/core/domain/entities/customer_appointment_list/customer_appointment_list.dart';
import 'package:snip_fair/core/domain/entities/customer_wallet_transaction_list/customer_wallet_transaction_list.dart';

class AuthPath {
  // Auth
  static const login = '/login';
  static const loginWithGoogle = '/login/google';
  static const registerCustomer = '/register/customer';
  static const registerStylist = '/register/stylist';
  static const forgotPassword = '/forgot-password';
  static const logout = '/user/logout';
  static const user = '/user'; // GET
  static const resendEmailOtp = '/user/resend-email-otp';
  static const verifyEmailOtp = '/user/verify-email-otp';

  //Costumer
  static const customerStylists = '/customer/stylist';
  static const customerProfile = '/customer/profile';
  static const customerStats = '/customer/stats';
  static const portfolio = '/customer/portfolio';
  static const toggleLike = '/like/toggle';
  static const customerAppointment = '/customer/appointment';

  /// Two-way reviews: the customer's own collections, kept apart.
  static const customerReviewsReceived = '/customer/reviews/received';
  static const customerReviewsWritten = '/customer/reviews/written';

  /// Reviews customers wrote about the signed-in stylist (published only).
  static const stylistReviewsReceived = '/stylist/reviews/received';
  static const customerPreferences = '/customer/preferences';
  static const customerBilling = '/customer/billing';
  static const customerNotificationSettings = '/customer/notification/settings';

  // Chats
  static const conversations = '/conversations';
  static const conversationsUnreadCount = '/conversations/unread-count';
  static const disputes = '/dispute/list';

  //Wallet
  static const customerWallet = '/wallet';
  static const customerWalletTransactions = '/wallet/transactions';
  static const withdrawFunds = '/wallet/withdraw';
  static const withdrawalLookup = '/wallet/withdrawals/lookup';

  /// Request header carrying a withdrawal or booking attempt's idempotency
  /// key.
  static const idempotencyKeyHeader = 'Idempotency-Key';

  /// Response header Laravel sets when it replays an already-accepted
  /// withdrawal instead of creating a new one.
  static const idempotentReplayedHeader = 'Idempotent-Replayed';

  //Payment
  static const customerPaymentTopUp = '/payment/topup';
  static const peachPaymentStatus = '/customer/payment/peach';

  //Profile
  static const updatePassword = '/user/password'; //PATCH
  static const platformSetting = '/platform-settings';
  static const updateUser = '/user';

  //Stylists
  static const updateBusinessInfo = '/stylist/basic/profile';
  static const updateIdentityInfo = '/stylist/identity';
  static const stylistProfile = '/stylist/profile';
  static const stylistSettings = '/stylist/settings';
  static const stylistPaymentMethods = '/stylist/payment-methods';
  static const updateAvatar = '/stylist/profile/avatar';
  static const updateBanner = '/stylist/profile/banner';
  static const createWork = '/stylist/work'; //POST
  static const workCategories = '/categories'; //GET
  static const workList = '/stylist/work/list'; //GET with Query Params,
  static const banks = '/banks'; //GET with Query Params,
  static const stats = '/stylist/stats'; //GET with Query Params,
  static const availability = '/stylist/appointment/availability';

  /// POST: genuine foreground use, for the 30-day inactivity rule.
  static const stylistActivity = '/stylist/activity';
  static const stylistAppointment = '/stylist/appointment';
  static const earnings = '/stylist/earnings';
  static const stylistEscrow = '/stylist/earnings/escrow';

  //Location
  static const updateLocationConsent = '/user/location/consent';
  static const updateCurrentLocation = '/user/location'; // Patch

  // Payment Requests
  static const paymentRequests = '/payment-requests';

  // Identity verification
  static const identityVerification = '/user/identity-verification';
  static const identityVerificationSessions =
      '/user/identity-verification/sessions';

  // Face verification (liveness only)
  static const faceVerification = '/user/face-verification';
  static const faceVerificationSessions = '/user/face-verification/sessions';
}

@LazySingleton()
class SnipFairBackendRemoteSource extends BaseRemoteSource
    implements
        AuthenticationRepository,
        ProfileRepository,
        AppointmentRepository {
  /// The shared client that retries GETs on transient failures (connection
  /// errors, timeouts, 502/503/504) — see `shouldRetryRequest`.
  Dio _clientWithRetry({bool requireAuth = true, bool optionalAuth = false}) =>
      getIt<HttpService>()
          .retryingClient(requireAuth: requireAuth, optionalAuth: optionalAuth);

  /// Polled endpoints never retry: the next poll tick is the retry, and a
  /// retrying poll could pile up behind a slow server.
  Dio _pollingClient() => getIt<HttpService>().client();

  @override
  Future<ApiResult<SimpleResponse>> forgotPassowrd(String email) {
    return run(() async {
      final client = getIt<HttpService>().client(requireAuth: false);
      await client.post<Map<String, dynamic>>(
        AuthPath.forgotPassword,
        data: {'email': email},
      );
      return ApiResult.success(data: SimpleResponse.fromJson({}));
    });
  }

  @override
  Future<ApiResult<User>> getUser() {
    return run(() async {
      final client = _clientWithRetry();
      final result = await client.get<Map<String, dynamic>>(AuthPath.user);
      return ApiResult.success(data: User.fromJson(result.data!));
    });
  }

  @override
  Future<ApiResult<LoginResponse>> login(LoginParams data) {
    return run(() async {
      final client = getIt<HttpService>().client(requireAuth: false);
      final result = await client.post<Map<String, dynamic>>(
        AuthPath.login,
        data: data.toJson(),
      );
      return ApiResult.success(data: LoginResponse.fromJson(result.data!));
    });
  }

  @override
  Future<ApiResult<SimpleResponse>> logout({String? accessToken}) {
    return run(() async {
      final client = getIt<HttpService>().client(
        requireAuth: accessToken == null,
      );
      await client.post<dynamic>(
        AuthPath.logout,
        options: Options(
          headers: {
            if (accessToken != null) 'Authorization': 'Bearer $accessToken',
          },
          sendTimeout: const Duration(seconds: 5),
          receiveTimeout: const Duration(seconds: 5),
          // A 401 here only confirms the token is already dead: never the
          // "Session expired" handling.
          extra: const {kSkipSessionExpiry: true},
        ),
      );
      return ApiResult.success(data: SimpleResponse.fromJson({}));
    });
  }

  @override
  Future<ApiResult<LoginResponse>> registerCustomer(RegisterParams data) {
    return run(() async {
      final client = getIt<HttpService>().client(requireAuth: false);
      final result = await client.post<Map<String, dynamic>>(
        AuthPath.registerCustomer,
        data: data.toJson(),
      );
      return ApiResult.success(data: LoginResponse.fromJson(result.data!));
    });
  }

  @override
  Future<ApiResult<LoginResponse>> registerStylist(RegisterParams data) {
    return run(() async {
      final client = getIt<HttpService>().client(requireAuth: false);
      final result = await client.post<Map<String, dynamic>>(
        AuthPath.registerStylist,
        data: data.toJson(),
      );
      return ApiResult.success(data: LoginResponse.fromJson(result.data!));
    });
  }

  @override
  Future<ApiResult<SimpleResponse>> resendVerificationEmail(String email) {
    return run(() async {
      final client = getIt<HttpService>().client();
      await client.post<Map<String, dynamic>>(
        AuthPath.resendEmailOtp,
        data: {'email': email},
      );
      return ApiResult.success(data: SimpleResponse.fromJson({}));
    });
  }

  @override
  Future<ApiResult<SimpleResponse>> updatePassword({
    required String currentPassword,
    required String newPassword,
  }) {
    return run(() async {
      final client = getIt<HttpService>().client();
      await client.patch<Map<String, dynamic>>(
        AuthPath.updatePassword,
        data: {
          'current_password': currentPassword,
          'password': newPassword,
          'password_confirmation': newPassword,
        },
      );
      return ApiResult.success(data: SimpleResponse.fromJson({}));
    });
  }

  @override
  Future<ApiResult<SimpleResponse>> verifyEmail(String otp) {
    return run(() async {
      final client = getIt<HttpService>().client();
      await client.post<Map<String, dynamic>>(
        AuthPath.verifyEmailOtp,
        data: {'otp': otp},
      );
      return ApiResult.success(data: SimpleResponse.fromJson({}));
    });
  }

  @override
  Future<ApiResult<SimpleResponse>> updateLocationConsent(bool value) {
    return run(() async {
      final client = getIt<HttpService>().client();
      await client.post<Map<String, dynamic>>(
        AuthPath.updateLocationConsent,
        data: {'consent_given': value},
      );
      return ApiResult.success(data: SimpleResponse.fromJson({}));
    });
  }

  @override
  Future<ApiResult<SimpleResponse>> updateUserLocation({
    required num latitude,
    required num longitude,
    required num accuracy,
  }) {
    return run(() async {
      final client = getIt<HttpService>().client();
      await client.patch<Map<String, dynamic>>(
        AuthPath.updateCurrentLocation,
        data: {
          'latitude': latitude,
          'longitude': longitude,
          'accuracy': accuracy,
        },
      );
      return ApiResult.success(data: SimpleResponse.fromJson({}));
    });
  }

  @override
  Future<ApiResult<PlatformSettings>> getPlatformSettings() {
    return run(() async {
      final client = _clientWithRetry(requireAuth: false);
      final result = await client.get<Map<String, dynamic>>(
        AuthPath.platformSetting,
      );
      return ApiResult.success(data: PlatformSettings.fromJson(result.data!));
    });
  }

  @override
  Future<ApiResult<SimpleResponse>> updateBusinessInfo({
    required String businessName,
    required String country,
    required String yearsOfExperience,
    required String bio,
    GeoPlace? addressPlace,
  }) {
    return run(() async {
      final client = getIt<HttpService>().client();
      await client.patch<Map<String, dynamic>>(
        AuthPath.updateBusinessInfo,
        data: {
          'business_name': businessName,
          'country': country,
          ...?addressPlace?.coordinateFields,
          'years_of_experience': yearsOfExperience,
          'bio': bio,
        },
      );
      return ApiResult.success(data: SimpleResponse.fromJson({}));
    });
  }

  @override
  Future<ApiResult<SimpleResponse>> updateIdentityInfo({
    required String documentNumber,
    required String filePath,
    required String photoPath,
  }) {
    return run(() async {
      final client = getIt<HttpService>().client(isFormDataRequest: true);
      final formData = FormData.fromMap({
        'identification_id': documentNumber,
        'identification_proof': await MultipartFile.fromFile(
          photoPath,
          filename: photoPath.split('/').last,
        ),
        'identification_file[]': await MultipartFile.fromFile(
          filePath,
          filename: filePath.split('/').last,
        ),
      });

      await client.post<Map<String, dynamic>>(
        AuthPath.updateIdentityInfo,
        data: formData,
        queryParameters: {'_method': 'PATCH'},
      );
      return ApiResult.success(data: SimpleResponse.fromJson({}));
    });
  }

  @override
  Future<ApiResult<SimpleResponse>> createPaymentMethod({
    required String accountNumber,
    required String accountName,
    required String bankName,
    required String routingNumber,
  }) {
    return run(() async {
      final client = getIt<HttpService>().client();
      await client.post<Map<String, dynamic>>(
        AuthPath.stylistPaymentMethods,
        data: {
          'account_number': accountNumber,
          'account_name': accountName,
          'bank_name': bankName,
          'routing_number': routingNumber,
        },
      );
      return ApiResult.success(data: SimpleResponse.fromJson({}));
    });
  }

  @override
  Future<ApiResult<SimpleResponse>> deletePaymentMethod(
    String paymentMethodId,
  ) {
    return run(() async {
      final client = getIt<HttpService>().client();
      await client.delete<Map<String, dynamic>>(
        '${AuthPath.stylistPaymentMethods}/$paymentMethodId',
      );
      return ApiResult.success(data: SimpleResponse.fromJson({}));
    });
  }

  @override
  Future<ApiResult<List<PaymentMethod>>> getPaymentMethods() {
    return run(() async {
      final client = _clientWithRetry();
      final response = await client.get<List<dynamic>>(
        AuthPath.stylistPaymentMethods,
      );
      return ApiResult.success(
        data: response.data!
            .map((e) => PaymentMethod.fromJson(e as Map<String, dynamic>))
            .toList(),
      );
    });
  }

  @override
  Future<ApiResult<SimpleResponse>> makePaymentMethodDefault(
    String paymentMethodId,
  ) {
    return run(() async {
      final client = getIt<HttpService>().client();
      await client.post<Map<String, dynamic>>(
        '${AuthPath.stylistPaymentMethods}/$paymentMethodId/default',
      );
      return ApiResult.success(data: SimpleResponse.fromJson({}));
    });
  }

  @override
  Future<ApiResult<SimpleResponse>> togglePaymentMethodActive(
    String paymentMethodId,
  ) {
    return run(() async {
      final client = getIt<HttpService>().client();
      await client.post<Map<String, dynamic>>(
        '${AuthPath.stylistPaymentMethods}/$paymentMethodId/toggle',
      );
      return ApiResult.success(data: SimpleResponse.fromJson({}));
    });
  }

  @override
  Future<ApiResult<SimpleResponse>> updatePaymentMethod({
    required String paymentMethodId,
    required String accountNumber,
    required String accountName,
    required String bankName,
    required String routingNumber,
  }) {
    return run(() async {
      final client = getIt<HttpService>().client();
      await client.patch<Map<String, dynamic>>(
        '${AuthPath.stylistPaymentMethods}/$paymentMethodId',
        data: {
          'account_number': accountNumber,
          'account_name': accountName,
          'bank_name': bankName,
          'routing_number': routingNumber,
        },
      );
      return ApiResult.success(data: SimpleResponse.fromJson({}));
    });
  }

  @override
  Future<ApiResult<StylistProfileDetails>> getStylistProfile() {
    return run(() async {
      final client = _clientWithRetry();
      final response = await client.get<Map<String, dynamic>>(
        AuthPath.stylistProfile,
      );
      return ApiResult.success(
        data: StylistProfileDetails.fromJson(response.data!),
      );
    });
  }

  @override
  Future<ApiResult<StylistSettings>> getStylistSettings() {
    return run(() async {
      final client = _clientWithRetry();
      final response = await client.get<Map<String, dynamic>>(
        AuthPath.stylistSettings,
      );
      return ApiResult.success(data: StylistSettings.fromJson(response.data!));
    });
  }

  @override
  Future<ApiResult<SimpleResponse>> updateStylistProfile({
    required String businessName,
    List<Social>? socials,
    List<String>? medias,
    String? firstName,
    String? lastName,
    String? phone,
    String? country,
    GeoPlace? addressPlace,
    String? yearsOfExperience,
    String? bio,
    String? gender,
  }) {
    return run(() async {
      final client = getIt<HttpService>().client(isFormDataRequest: true);
      final formData = FormData.fromMap({
        'business_name': businessName,
        if (firstName != null) 'first_name': firstName,
        if (lastName != null) 'last_name': lastName,
        if (phone != null) 'phone': phone,
        if (country != null) 'country': country,
        if (country != null) ...?addressPlace?.coordinateFields,
        if (yearsOfExperience != null) 'years_of_experience': yearsOfExperience,
        if (bio != null) 'bio': bio,
        if (gender != null) 'gender': gender,
        // Laravel: an omitted `socials` keeps the stylist's links and an
        // empty list removes them all; an omitted `media` keeps the existing
        // work images. Null therefore means "leave unchanged".
        if (socials != null)
          'socials': jsonEncode(socials.map((e) => e.toJson()).toList()),
        if (medias != null && medias.isNotEmpty)
          for (int i = 0; i < medias.length; i++)
            'media[$i]': medias[i].isLocalFilePath
                ? await MultipartFile.fromFile(
                    medias[i],
                    filename: medias[i].split('/').last,
                  )
                : medias[i].completeImagePath(),
      });
      await client.post<Map<String, dynamic>>(
        AuthPath.stylistProfile,
        queryParameters: {'_method': 'PATCH'},
        data: formData,
      );
      return ApiResult.success(
        data: SimpleResponse.fromJson({}),
      );
    });
  }

  @override
  Future<ApiResult<SimpleResponse>> updateStylistSettings(
    StylistSettings settings,
  ) {
    return run(() async {
      final client = getIt<HttpService>().client();
      await client.put<Map<String, dynamic>>(
        AuthPath.stylistSettings,
        data: settings.toJson(),
      );
      return ApiResult.success(data: SimpleResponse.fromJson({}));
    });
  }

  @override
  Future<ApiResult<SimpleResponse>> updateAvatar(String filePath) {
    return run(() async {
      final client = getIt<HttpService>().client(isFormDataRequest: true);
      final formData = FormData.fromMap({
        'avatar': await MultipartFile.fromFile(
          filePath,
          filename: filePath.split('/').last,
        ),
      });

      await client.post<Map<String, dynamic>>(
        AuthPath.updateAvatar,
        data: formData,
      );
      return ApiResult.success(data: SimpleResponse.fromJson({}));
    });
  }

  @override
  Future<ApiResult<SimpleResponse>> updateBanner(String filePath) {
    return run(() async {
      final client = getIt<HttpService>().client(isFormDataRequest: true);
      final formData = FormData.fromMap({
        'avatar': await MultipartFile.fromFile(
          filePath,
          filename: filePath.split('/').last,
        ),
      });

      await client.post<Map<String, dynamic>>(
        AuthPath.updateBanner,
        data: formData,
      );
      return ApiResult.success(data: SimpleResponse.fromJson({}));
    });
  }

  @override
  Future<ApiResult<SimpleResponse>> createWork({
    required String title,
    required String categoryId,
    required String price,
    required String description,
    required String duration,
    required List<String> images,
  }) {
    return run(() async {
      final client = getIt<HttpService>().client(isFormDataRequest: true);
      final formData = FormData.fromMap({
        'title': title,
        'category_id': categoryId,
        'price': price,
        'duration': duration,
        'description': description,
        'tags': 'all',
        for (int i = 0; i < images.length; i++)
          'media[$i]': images[i].isLocalFilePath
              ? await MultipartFile.fromFile(
                  images[i],
                  filename: images[i].split('/').last,
                )
              : images[i],
      });

      await client.post<Map<String, dynamic>>(
        AuthPath.createWork,
        data: formData,
      );
      return ApiResult.success(data: SimpleResponse.fromJson({}));
    });
  }

  @override
  Future<ApiResult<SimpleResponse>> deleteWork(String workId) {
    return run(() async {
      final client = getIt<HttpService>().client();
      await client.delete<Map<String, dynamic>>(
        '${AuthPath.createWork}/$workId',
      );
      return ApiResult.success(data: SimpleResponse.fromJson({}));
    });
  }

  @override
  Future<ApiResult<WorkItem>> fetchWorkById(String workId) {
    return run(() async {
      final client = _clientWithRetry();
      final response = await client.get<Map<String, dynamic>>(
        '${AuthPath.createWork}/$workId',
      );
      return ApiResult.success(data: WorkItem.fromJson(response.data!));
    });
  }

  @override
  Future<ApiResult<List<WorkCategory>>> fetchWorkCategories() {
    return run(() async {
      final client = _clientWithRetry(requireAuth: false);
      final response = await client.get<List<dynamic>>(
        AuthPath.workCategories,
      );
      return ApiResult.success(
        data: response.data!
            .map(
              (json) => WorkCategory.fromJson(json as Map<String, dynamic>),
            )
            .toList(),
      );
    });
  }

  @override
  Future<ApiResult<WorkList>> fetchWorks({
    String? query,
    String? categoryId,
    String? page,
    int? perPage,
  }) {
    return run(() async {
      final client = _clientWithRetry();
      final response = await client.get<Map<String, dynamic>>(
        AuthPath.workList,
        queryParameters: {
          if (query != null) 'query': query,
          if (categoryId != null) 'category_id': categoryId,
          if (page != null) 'page': page,
          if (perPage != null) 'per_page': perPage,
        },
      );
      return ApiResult.success(
        data: WorkList.fromJson(response.data!),
      );
    });
  }

  @override
  Future<ApiResult<SimpleResponse>> updateWork(
    String workId, {
    required String title,
    required String categoryId,
    required String price,
    required String description,
    required String duration,
    required List<String> images,
  }) {
    return run(() async {
      final client = getIt<HttpService>().client(isFormDataRequest: true);
      final formData = FormData.fromMap({
        'title': title,
        'category_id': categoryId,
        'price': price,
        'duration': duration,
        'description': description,
        'tags': 'all',
        for (int i = 0; i < images.length; i++)
          'media[$i]': images[i].isLocalFilePath
              ? await MultipartFile.fromFile(
                  images[i],
                  filename: images[i].split('/').last,
                )
              : images[i].completeImagePath(),
      });

      await client.post<Map<String, dynamic>>(
        '${AuthPath.createWork}/$workId',
        data: formData,
      );
      return ApiResult.success(data: SimpleResponse.fromJson({}));
    });
  }

  @override
  Future<ApiResult<SimpleResponse>> updateWorkAvailability(
    String workId, {
    required bool isAvailable,
  }) {
    return run(() async {
      final client = getIt<HttpService>().client();

      await client.put<Map<String, dynamic>>(
        '${AuthPath.createWork}/$workId/status',
        data: {
          'is_available': isAvailable,
        },
      );
      return ApiResult.success(data: SimpleResponse.fromJson({}));
    });
  }

  @override
  Future<ApiResult<List<Bank>>> getBanks() {
    return run(() async {
      final client = _clientWithRetry();
      final response = await client.get<List<dynamic>>(
        AuthPath.banks,
      );
      return ApiResult.success(
        data: response.data!
            .map(
              (json) => Bank.fromJson(json as Map<String, dynamic>),
            )
            .toList(),
      );
    });
  }

  @override
  Future<ApiResult<StylistStats>> getStylistStats() {
    return run(() async {
      final client = _clientWithRetry();
      final response = await client.get<Map<String, dynamic>>(
        AuthPath.stats,
      );
      return ApiResult.success(
        data: StylistStats.fromJson(response.data!),
      );
    });
  }

  @override
  Future<ApiResult<StylistAppointment>> getStylistAppointmentById(String id) {
    return run(() async {
      final client = _clientWithRetry();
      final response = await client.get<Map<String, dynamic>>(
        '${AuthPath.stylistAppointment}/$id',
      );
      return ApiResult.success(
        data: StylistAppointment.fromJson(response.data!),
      );
    });
  }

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
  }) {
    return run(() async {
      final client = _clientWithRetry();
      final response = await client.get<Map<String, dynamic>>(
        '${AuthPath.stylistAppointment}/list',
        queryParameters: {
          if (query != null) 'query': query,
          if (categoryId != null) 'category_id': categoryId,
          if (page != null) 'page': page,
          if (perPage != null) 'per_page': perPage,
          if (customerId != null) 'customer_id': customerId,
          if (portfolioId != null) 'portfolio_id': portfolioId,
          if (status != null) 'status': status,
          if (sort != null) 'sort': sort,
        },
      );
      return ApiResult.success(
        data: StylistAppointmentList.fromJson(response.data!),
      );
    });
  }

  @override
  Future<ApiResult<AvailabilitySchedule>> getAvailability() {
    return run(() async {
      final client = _clientWithRetry();
      final response = await client.get<Map<String, dynamic>>(
        AuthPath.availability,
      );
      return ApiResult.success(
        data: AvailabilitySchedule.fromJson(response.data!),
      );
    });
  }

  @override
  Future<ApiResult<SimpleResponse>> updateStylistAppointment(
    String id, {
    required String verdict,
    String? code,
  }) {
    return run(() async {
      final client = getIt<HttpService>().client();
      await client.post<Map<String, dynamic>>(
        '${AuthPath.stylistAppointment}/$id',
        data: {
          'verdict': verdict,
          if (code != null) 'code': code,
        },
      );
      return ApiResult.success(
        data: SimpleResponse.fromJson({}),
      );
    });
  }

  @override
  Future<ApiResult<SimpleResponse>> reportStylistActivity() {
    return run(() async {
      final client = getIt<HttpService>().client();
      await client.post<dynamic>(AuthPath.stylistActivity);
      return ApiResult.success(data: SimpleResponse.fromJson({}));
    });
  }

  @override
  Future<ApiResult<SimpleResponse>> updateAvailability({
    bool? isAvailable,
    List<ScheduleParams>? schedules,
  }) {
    return run(() async {
      final client = getIt<HttpService>().client();
      await client.post<Map<String, dynamic>>(
        AuthPath.availability,
        data: {
          if (isAvailable != null) 'is_available': isAvailable,
          if (schedules != null)
            'schedules': schedules.map((e) => e.toJson()).toList(),
        },
      );
      return ApiResult.success(
        data: SimpleResponse.fromJson({}),
      );
    });
  }

  @override
  Future<ApiResult<StylistEarnings>> getEarnings() {
    return run(() async {
      final client = _clientWithRetry();
      final response = await client.get<Map<String, dynamic>>(
        AuthPath.earnings,
      );
      return ApiResult.success(
        data: StylistEarnings.fromJson(response.data!),
      );
    });
  }

  @override
  Future<ApiResult<EscrowBreakdown>> getStylistEscrowBreakdown() {
    return run(() async {
      final client = _clientWithRetry();
      final response = await client.get<Map<String, dynamic>>(
        AuthPath.stylistEscrow,
      );
      return ApiResult.success(
        data: EscrowBreakdown.fromJson(response.data!),
      );
    });
  }

  @override
  Future<ApiResult<SimpleResponse>> updateUser({
    bool? useLocation,
    String? address,
    GeoPlace? addressPlace,
    String? fcmToken,
  }) {
    return run(() async {
      final client = getIt<HttpService>().client();
      await client.patch<Map<String, dynamic>>(
        AuthPath.updateUser,
        data: {
          if (useLocation != null) 'use_location': useLocation,
          if (address != null) 'country': address,
          if (address != null) ...?addressPlace?.coordinateFields,
          if (fcmToken != null) 'firebase_device_token': fcmToken,
        },
      );
      return ApiResult.success(data: SimpleResponse.fromJson({}));
    });
  }

  @override
  Future<ApiResult<CustomerProfileDetails>> getCustomerProfile() {
    return run(() async {
      final client = _clientWithRetry();
      final response = await client.get<Map<String, dynamic>>(
        AuthPath.customerProfile,
      );
      return ApiResult.success(
        data: CustomerProfileDetails.fromJson(response.data!),
      );
    });
  }

  @override
  Future<ApiResult<CustomerStats>> getCustomerStats() {
    return run(() async {
      final client = _clientWithRetry();
      final response = await client.get<Map<String, dynamic>>(
        AuthPath.customerStats,
      );
      return ApiResult.success(
        data: CustomerStats.fromJson(response.data!),
      );
    });
  }

  @override
  Future<ApiResult<SellerDetails>> customerFetchStylistById(String id) {
    return run(() async {
      final client = _clientWithRetry(optionalAuth: true);
      final response = await client.get<Map<String, dynamic>>(
        '${AuthPath.customerStylists}/$id',
      );
      return ApiResult.success(
        data: SellerDetails.fromJson(response.data!),
      );
    });
  }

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
  }) {
    return run(() async {
      final client = _clientWithRetry(optionalAuth: true);
      final response = await client.get<Map<String, dynamic>>(
        '${AuthPath.customerStylists}/list',
        queryParameters: {
          if (query != null) 'query': query,
          if (categoryId != null) 'category_id': categoryId,
          if (page != null) 'page': page,
          if (perPage != null) 'per_page': perPage,
          if (sort != null) 'sort': sort,
          if (favourite != null) 'favourite': favourite,
          if (topRated != null) 'top_rated': topRated,
          if (online != null) 'online': online,
          if (highestRated != null) 'highest_rated': highestRated,
          if (lowestPrice != null) 'lowest_price': lowestPrice,
          if (minPrice != null) 'min_price': minPrice,
          if (maxPrice != null) 'max_price': maxPrice,
        },
      );
      return ApiResult.success(
        data: StylistList.fromJson(response.data!),
      );
    });
  }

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
  }) {
    return run(() async {
      final client = _clientWithRetry(optionalAuth: true);
      final response = await client.get<Map<String, dynamic>>(
        '${AuthPath.portfolio}/list',
        queryParameters: {
          if (query != null) 'query': query,
          if (categoryId != null) 'category_id': categoryId,
          if (stylistId != null) 'stylist_id': stylistId,
          if (page != null) 'page': page,
          if (perPage != null) 'per_page': perPage,
          if (sort != null) 'sort': sort,
          if (favourite != null) 'favourite': favourite,
          if (topRated != null) 'top_rated': topRated,
          if (online != null) 'online': online,
          if (highestRated != null) 'highest_rated': highestRated,
          if (lowestPrice != null) 'lowest_price': lowestPrice,
          if (minPrice != null) 'min_price': minPrice,
          if (maxPrice != null) 'max_price': maxPrice,
        },
      );
      return ApiResult.success(
        data: SellerPortfolioList.fromJson(response.data!),
      );
    });
  }

  @override
  Future<ApiResult<CustomerWallet>> getWallet() {
    return run(() async {
      final client = _clientWithRetry();
      final response = await client.get<Map<String, dynamic>>(
        AuthPath.customerWallet,
      );
      return ApiResult.success(
        data: CustomerWallet.fromJson(response.data!),
      );
    });
  }

  @override
  Future<ApiResult<CustomerWalletTransactionList>> getWalletTransactions({
    String? page,
    int? perPage = 10,
  }) {
    return run(() async {
      final client = _clientWithRetry();
      final response = await client.get<Map<String, dynamic>>(
        AuthPath.customerWalletTransactions,
        queryParameters: {
          if (page != null) 'page': page,
          if (perPage != null) 'per_page': perPage,
        },
      );
      return ApiResult.success(
        data: CustomerWalletTransactionList.fromJson(response.data!),
      );
    });
  }

  @override
  Future<ApiResult<CheckoutPaymentData>> initializeWalletTopUp({
    required num amount,
  }) {
    return run(() async {
      final client = getIt<HttpService>().client();
      peachLog('POST ${AuthPath.customerPaymentTopUp} amount=$amount');
      final response = await client.post<Map<String, dynamic>>(
        AuthPath.customerPaymentTopUp,
        data: {
          'type': 'topup',
          'amount': amount,
        },
      );
      final checkout = CheckoutPaymentData.fromJson(response.data!);
      // Shape only: never the redirect URL or checkout id.
      peachLog(
        'POST ${AuthPath.customerPaymentTopUp} -> HTTP ${response.statusCode} '
        'deposit=${checkout.depositId ?? 'none'} '
        'initialized=${checkout.isInitialized} '
        'hasRedirect=${checkout.redirectUrl?.isNotEmpty ?? false}',
      );
      return ApiResult.success(data: checkout);
    });
  }

  @override
  Future<ApiResult<PaymentReconciliation>> reconcilePeachPayment(
    String depositId,
  ) {
    return run(() async {
      final client = getIt<HttpService>().client();
      peachLog('GET ${AuthPath.peachPaymentStatus}/$depositId/status');
      final response = await client.get<Map<String, dynamic>>(
        '${AuthPath.peachPaymentStatus}/$depositId/status',
      );
      final payment = PaymentReconciliation.fromJson(response.data!);
      peachLog(
        'GET ${AuthPath.peachPaymentStatus}/$depositId/status -> '
        'HTTP ${response.statusCode} status=${payment.status ?? 'none'} '
        'settled=${payment.settled} purpose=${payment.purpose ?? 'none'} '
        'message="${payment.message ?? ''}"',
      );
      return ApiResult.success(data: payment);
    });
  }

  @override
  Future<ApiResult<LikeResponse>> toggleLike({
    required String type,
    required String typeId,
  }) {
    return run(() async {
      final client = getIt<HttpService>().client();
      final response = await client.post<Map<String, dynamic>>(
        AuthPath.toggleLike,
        data: {
          'type': type,
          'type_id': typeId,
        },
      );
      return ApiResult.success(data: LikeResponse.fromJson(response.data!));
    });
  }

  @override
  Future<ApiResult<SellerPortfolio>> customerFetchPortfolioById({String? id}) {
    return run(() async {
      final client = _clientWithRetry(optionalAuth: true);
      final response = await client.get<Map<String, dynamic>>(
        '${AuthPath.portfolio}/$id',
      );
      return ApiResult.success(
        data: SellerPortfolio.fromJson(response.data!),
      );
    });
  }

  @override
  Future<ApiResult<CustomerAppointment>> createAppointment({
    required String portfolioId,
    required String date,
    required String time,
    String? note,
    String? address,
    String? idempotencyKey,
  }) {
    return run(() async {
      // No retry interceptor: a resend is the booking cubit's decision, made
      // with the same idempotency key.
      final client = getIt<HttpService>().client();
      final response = await client.post<Map<String, dynamic>>(
        '${AuthPath.customerAppointment}/book',
        data: {
          'portfolio_id': portfolioId,
          'selected_date': date,
          'selected_time': time,
          'payment_method': 'wallet',
          if (address != null) 'address': address,
          if (note != null) 'extra': note,
        },
        options: Options(
          headers: {
            if (idempotencyKey != null)
              AuthPath.idempotencyKeyHeader: idempotencyKey,
          },
        ),
      );
      return ApiResult.success(
        data: CustomerAppointment.fromJson(response.data!),
      );
    });
  }

  @override
  Future<ApiResult<CheckoutPaymentData>> createAppointmentWithCard({
    required String portfolioId,
    required String date,
    required String time,
    String? note,
    String? address,
    String? idempotencyKey,
  }) {
    return run(() async {
      // No retry interceptor: a resend is the booking cubit's decision, made
      // with the same idempotency key.
      final client = getIt<HttpService>().client();
      final response = await client.post<Map<String, dynamic>>(
        '${AuthPath.customerAppointment}/book',
        data: {
          'portfolio_id': portfolioId,
          'selected_date': date,
          'selected_time': time,
          'payment_method': 'card',
          if (address != null) 'address': address,
          if (note != null) 'extra': note,
        },
        options: Options(
          headers: {
            if (idempotencyKey != null)
              AuthPath.idempotencyKeyHeader: idempotencyKey,
          },
        ),
      );
      return ApiResult.success(
        data: CheckoutPaymentData.fromJson(response.data!),
      );
    });
  }

  @override
  Future<ApiResult<BookingAttemptStatus>> bookingAttemptStatus(
    String idempotencyKey,
  ) {
    return run(() async {
      // No retry interceptor: the booking cubit decides what happens next.
      final client = getIt<HttpService>().client();
      final response = await client.get<Map<String, dynamic>>(
        '${AuthPath.customerAppointment}/book/attempts/'
        '${Uri.encodeComponent(idempotencyKey)}',
      );
      return ApiResult.success(
        data: BookingAttemptStatus.fromJson(response.data!),
      );
    });
  }

  @override
  Future<ApiResult<CheckoutPaymentData>> retryAppointmentCardPayment(
    String appointmentId,
  ) {
    return run(() async {
      final client = getIt<HttpService>().client();
      final response = await client.post<Map<String, dynamic>>(
        '${AuthPath.customerAppointment}/$appointmentId/payment/card',
      );
      return ApiResult.success(
        data: CheckoutPaymentData.fromJson(response.data!),
      );
    });
  }

  @override
  Future<ApiResult<CustomerAppointment>> getCustomerAppointmentById(
    String appointmentId,
  ) {
    return run(() async {
      final client = _clientWithRetry();
      final response = await client.get<Map<String, dynamic>>(
        '${AuthPath.customerAppointment}/$appointmentId',
      );
      return ApiResult.success(
        data: CustomerAppointment.fromJson(response.data!),
      );
    });
  }

  @override
  Future<ApiResult<CustomerAppointmentList>> getCustomerAppointments({
    String? page,
    String? perPage,
  }) {
    return run(() async {
      final client = _clientWithRetry();
      final response = await client.get<Map<String, dynamic>>(
        '${AuthPath.customerAppointment}/list',
        queryParameters: {
          if (page != null) 'page': page,
          if (perPage != null) 'per_page': perPage,
        },
      );
      return ApiResult.success(
        data: CustomerAppointmentList.fromJson(response.data!),
      );
    });
  }

  @override
  Future<ApiResult<List<ChatConversation>>> getChatConversations() {
    return run(() async {
      final client = _clientWithRetry();
      final response = await client.get<List<dynamic>>(
        AuthPath.conversations,
      );
      return ApiResult.success(
        data: response.data!
            .map<ChatConversation>(
              (json) => ChatConversation.fromJson(json as Map<String, dynamic>),
            )
            .toList(),
      );
    });
  }

  @override
  Future<ApiResult<int>> getConversationsUnreadCount() {
    return run(() async {
      final client = _pollingClient();
      final response = await client.get<Map<String, dynamic>>(
        AuthPath.conversationsUnreadCount,
      );
      final count = (response.data?['unread_count'] as num?)?.toInt() ?? 0;
      return ApiResult.success(data: count);
    });
  }

  @override
  Future<ApiResult<ChatMessageList>> getChatMessages(
    String conversationId, {
    int? afterId,
  }) {
    return run(() async {
      final client = _pollingClient();
      final response = await client.get<Map<String, dynamic>>(
        '${AuthPath.conversations}/$conversationId/messages',
        queryParameters: {if (afterId != null) 'after_id': afterId},
      );
      return ApiResult.success(
        data: ChatMessageList.fromJson(response.data!),
      );
    });
  }

  @override
  Future<ApiResult<SimpleResponse>> markMessageAsRead({
    required String conversationId,
    required String messageId,
  }) {
    return run(() async {
      final client = getIt<HttpService>().client();
      await client.post<Map<String, dynamic>>(
        '${AuthPath.conversations}/$conversationId/messages/$messageId/read',
      );
      return ApiResult.success(
        data: SimpleResponse.fromJson({}),
      );
    });
  }

  @override
  Future<ApiResult<SimpleResponse>> sendMessage({
    required String conversationId,
    required String text,
  }) {
    return run(() async {
      final client = getIt<HttpService>().client();
      await client.post<Map<String, dynamic>>(
        '${AuthPath.conversations}/$conversationId/messages',
        data: {
          'text': text,
        },
      );
      return ApiResult.success(
        data: SimpleResponse.fromJson({}),
      );
    });
  }

  @override
  Future<ApiResult<ChatConversation>> startConversation({
    required String recipientId,
  }) {
    return run(() async {
      final client = getIt<HttpService>().client();
      final response = await client.post<Map<String, dynamic>>(
        AuthPath.conversations,
        data: {
          'recipient_id': recipientId,
        },
      );
      return ApiResult.success(
        data: ChatConversation.fromJson(response.data!),
      );
    });
  }

  @override
  Future<ApiResult<SimpleResponse>> disputeCustomerAppointment(
    String id, {
    required String comment,
    required List<String> images,
  }) {
    return run(() async {
      final client = getIt<HttpService>().client();
      final formData = FormData.fromMap({
        'comment': comment,
        for (int i = 0; i < images.length; i++)
          'images[$i]': await MultipartFile.fromFile(
            images[i],
            filename: images[i].split('/').last,
          ),
      });
      await client.post<Map<String, dynamic>>(
        '${AuthPath.customerAppointment}/$id/dispute',
        data: formData,
      );
      return ApiResult.success(
        data: SimpleResponse.fromJson({}),
      );
    });
  }

  @override
  Future<ApiResult<StylistCustomerProfile>> getStylistCustomerProfile(
    String appointmentId, {
    int page = 1,
  }) {
    return run(() async {
      final client = _clientWithRetry();
      final response = await client.get<Map<String, dynamic>>(
        '${AuthPath.stylistAppointment}/$appointmentId/customer-profile',
        queryParameters: {'page': page},
      );
      final profile = StylistCustomerProfile.tryParse(response.data);
      if (profile == null) {
        throw const FormatException('Unexpected customer profile response');
      }
      return ApiResult.success(data: profile);
    });
  }

  @override
  Future<ApiResult<SimpleResponse>> reviewCustomerAsStylist(
    String appointmentId,
    StylistCustomerReviewInput input,
  ) {
    return run(() async {
      final client = getIt<HttpService>().client();
      await client.post<Map<String, dynamic>>(
        '${AuthPath.stylistAppointment}/$appointmentId/customer-review',
        data: input.toJson(),
      );
      return ApiResult.success(data: SimpleResponse.fromJson({}));
    });
  }

  @override
  Future<ApiResult<ReceivedCustomerReviews>> getMyReceivedReviews({
    int page = 1,
  }) {
    return run(() async {
      final client = _clientWithRetry();
      final response = await client.get<Map<String, dynamic>>(
        AuthPath.customerReviewsReceived,
        queryParameters: {'page': page},
      );
      return ApiResult.success(
        data: ReceivedCustomerReviews.fromJson(response.data),
      );
    });
  }

  @override
  Future<ApiResult<WrittenStylistReviewPage>> getMyWrittenReviews({
    int page = 1,
  }) {
    return run(() async {
      final client = _clientWithRetry();
      final response = await client.get<Map<String, dynamic>>(
        AuthPath.customerReviewsWritten,
        queryParameters: {'page': page},
      );
      return ApiResult.success(
        data: WrittenStylistReviewPage.fromJson(response.data),
      );
    });
  }

  @override
  Future<ApiResult<SimpleResponse>> reportReceivedReview(
    int reviewId, {
    required String reason,
    String? details,
  }) {
    return run(() async {
      final client = getIt<HttpService>().client();
      await client.post<Map<String, dynamic>>(
        '${AuthPath.customerReviewsReceived}/$reviewId/report',
        data: {
          'reason': reason,
          if (details != null && details.trim().isNotEmpty)
            'details': details.trim(),
        },
      );
      return ApiResult.success(data: SimpleResponse.fromJson({}));
    });
  }

  @override
  Future<ApiResult<CustomerReviewPage>> getStylistReceivedReviews({
    int page = 1,
  }) {
    return run(() async {
      final client = _clientWithRetry();
      final response = await client.get<Map<String, dynamic>>(
        AuthPath.stylistReviewsReceived,
        queryParameters: {'page': page},
      );
      final data = response.data?['data'];
      return ApiResult.success(
        data: CustomerReviewPage.fromJson(data is Map ? data['reviews'] : null),
      );
    });
  }

  @override
  Future<ApiResult<SimpleResponse>> reportStylistReview(
    int reviewId, {
    required String reason,
    String? details,
  }) {
    return run(() async {
      final client = getIt<HttpService>().client();
      await client.post<Map<String, dynamic>>(
        '/stylist/reviews/$reviewId/report',
        data: {
          'reason': reason,
          if (details != null && details.trim().isNotEmpty)
            'details': details.trim(),
        },
      );
      return ApiResult.success(data: SimpleResponse.fromJson({}));
    });
  }

  @override
  Future<ApiResult<SimpleResponse>> reviewCustomerAppointment(
    String id, {
    required int rating,
    String? comment,
  }) {
    return run(() async {
      final client = getIt<HttpService>().client();

      await client.post<Map<String, dynamic>>(
        '${AuthPath.customerAppointment}/$id/review',
        data: {
          'rating': rating,
          if (comment != null) 'review': comment,
        },
      );
      return ApiResult.success(
        data: SimpleResponse.fromJson({}),
      );
    });
  }

  @override
  Future<ApiResult<TipResponse>> tipCustomerAppointment(
    String id, {
    required double amount,
    String paymentMethod = 'wallet',
  }) {
    return run(() async {
      final client = getIt<HttpService>().client();
      peachLog('POST ${AuthPath.customerAppointment}/$id/tip '
          'method=$paymentMethod');
      final response = await client.post<Map<String, dynamic>>(
        '${AuthPath.customerAppointment}/$id/tip',
        // Laravel validates `decimal:0,2`: always two decimals, as a string.
        data: {
          'amount': amount.toStringAsFixed(2),
          'payment_method': paymentMethod,
        },
      );
      final tip = TipResponse.fromJson(response.data!);
      // Shape only: never the redirect URL or checkout id.
      peachLog('POST ${AuthPath.customerAppointment}/$id/tip -> '
          'HTTP ${response.statusCode} code=${tip.code ?? 'none'} '
          'deposit=${tip.checkout?.depositId ?? 'none'}');
      return ApiResult.success(data: tip);
    });
  }

  @override
  Future<ApiResult<SimpleResponse>> updateCustomerAppointment(
    String id, {
    required String verdict,
  }) {
    return run(() async {
      final client = getIt<HttpService>().client();

      await client.patch<Map<String, dynamic>>(
        '${AuthPath.customerAppointment}/$id',
        data: {
          'verdict': verdict,
        },
      );
      return ApiResult.success(
        data: SimpleResponse.fromJson({}),
      );
    });
  }

  @override
  Future<ApiResult<DisputeList>> getDisputes({String? cursor, int? perPage}) {
    return run(() async {
      final client = _clientWithRetry();
      final response = await client.get<Map<String, dynamic>>(
        AuthPath.disputes,
        queryParameters: {
          // The API paginates by cursor under the `page` query name.
          if (cursor != null) 'page': cursor,
          if (perPage != null) 'per_page': perPage,
        },
      );
      return ApiResult.success(
        data: DisputeList.fromJson(response.data!),
      );
    });
  }

  @override
  Future<ApiResult<SimpleResponse>> updateCustomerProfile({
    String? avatar,
    String? firstName,
    String? lastName,
    String? phone,
    String? country,
    GeoPlace? addressPlace,
    String? yearsOfExperience,
    String? bio,
    String? gender,
  }) {
    return run(() async {
      final client = getIt<HttpService>().client(isFormDataRequest: true);

      final formData = FormData.fromMap({
        if (firstName != null) 'first_name': firstName,
        if (lastName != null) 'last_name': lastName,
        if (phone != null) 'phone': phone,
        if (country != null) 'country': country,
        if (country != null) ...?addressPlace?.coordinateFields,
        if (bio != null) 'bio': bio,
        if (gender != null) 'gender': gender,
        if (avatar != null)
          'avatar': avatar.isLocalFilePath
              ? await MultipartFile.fromFile(
                  avatar,
                  filename: avatar.split('/').last,
                )
              : avatar.completeImagePath(),
      });

      await client.post<Map<String, dynamic>>(
        AuthPath.customerProfile,
        queryParameters: {'_method': 'PATCH'},
        data: formData,
      );
      return ApiResult.success(
        data: SimpleResponse.fromJson({}),
      );
    });
  }

  /// `{"amount": "150.00", "method": 12}`: rands with exactly two decimals
  /// and the stylist's payment-method id as an integer.
  @visibleForTesting
  static Map<String, dynamic> withdrawalBody(
    String paymentMethodId,
    double amount,
  ) =>
      {
        'amount': amount.toStringAsFixed(2),
        'method': int.tryParse(paymentMethodId) ?? paymentMethodId,
      };

  @override
  Future<ApiResult<WithdrawalSubmission>> requestPayout(
    String paymentMethodId,
    double amount, {
    required String idempotencyKey,
  }) {
    return run(() async {
      // No retry interceptor: a resend is the caller's decision, made with
      // the same idempotency key.
      final client = getIt<HttpService>().client();

      // Laravel answers 204 with an empty body, so the body is not typed as a
      // JSON map (an empty body must not turn a success into a failure).
      final response = await client.post<dynamic>(
        AuthPath.withdrawFunds,
        data: withdrawalBody(paymentMethodId, amount),
        options: Options(
          headers: {AuthPath.idempotencyKeyHeader: idempotencyKey},
        ),
      );
      return ApiResult.success(
        data: WithdrawalSubmission(
          amount: amount,
          replayed:
              response.headers.value(AuthPath.idempotentReplayedHeader)?.trim() ==
                  'true',
        ),
      );
    });
  }

  @override
  Future<ApiResult<WithdrawalLookup>> lookupWithdrawal(String idempotencyKey) {
    return run(() async {
      // No retry interceptor: the stylist checks again on their own.
      final client = getIt<HttpService>().client();
      try {
        final response = await client.get<Map<String, dynamic>>(
          AuthPath.withdrawalLookup,
          queryParameters: {'idempotency_key': idempotencyKey},
        );
        final withdrawal = response.data?['withdrawal'];
        if (withdrawal is! Map<String, dynamic>) {
          throw const FormatException('Unexpected withdrawal lookup body');
        }
        return ApiResult.success(
          data: WithdrawalLookupFound(WithdrawalRecord.fromJson(withdrawal)),
        );
      } on DioException catch (e) {
        // Only Laravel's own "not recorded" answer counts: a bare 404 (say,
        // a backend without this route) proves nothing.
        final body = e.response?.data;
        if (e.response?.statusCode == 404 &&
            body is Map<String, dynamic> &&
            body['code'] == withdrawalNotFoundCode) {
          return const ApiResult.success(data: WithdrawalLookupNotFound());
        }
        rethrow;
      }
    });
  }

  static const withdrawalNotFoundCode = 'WITHDRAWAL_NOT_FOUND';

  @override
  Future<ApiResult<SimpleResponse>> requestAccountClosure() {
    // Accounts are never deleted outright: this asks Snipfair to close
    // the account and erase personal data (Snipfair decides; payment
    // records are kept by law).
    return run(() async {
      final client = getIt<HttpService>().client();
      final response = await client.post<Map<String, dynamic>>(
        '${AuthPath.user}/privacy-requests',
      );
      return ApiResult.success(
        data: SimpleResponse.fromJson(response.data ?? {}),
      );
    });
  }

  @override
  Future<ApiResult<NotificationsList>> getNotifications({
    String? page,
    int? perPage,
  }) {
    return run(() async {
      final client = _clientWithRetry();
      final response = await client.get<Map<String, dynamic>>(
        '${AuthPath.user}/notifications',
        queryParameters: {
          if (page != null) 'page': page,
          if (perPage != null) 'per_page': perPage.toString(),
        },
      );
      return ApiResult.success(
        data: NotificationsList.fromJson(response.data!),
      );
    });
  }

  @override
  Future<ApiResult<SimpleResponse>> disputeStylistAppointment(
    String id, {
    required String comment,
    required List<String> images,
  }) {
    return run(() async {
      final client = getIt<HttpService>().client(isFormDataRequest: true);

      final formData = FormData.fromMap({
        'comment': comment,
        for (int i = 0; i < images.length; i++)
          'images[$i]': await MultipartFile.fromFile(
            images[i],
            filename: images[i].split('/').last,
          ),
      });

      await client.post<Map<String, dynamic>>(
        '${AuthPath.stylistAppointment}/$id/dispute',
        data: formData,
      );
      return ApiResult.success(
        data: SimpleResponse.fromJson({}),
      );
    });
  }

  @override
  Future<ApiResult<SimpleResponse>> submitAppointmentProof(
    String id, {
    required String comment,
    required List<String> images,
  }) {
    return run(() async {
      final client = getIt<HttpService>().client(isFormDataRequest: true);

      final formData = FormData.fromMap({
        'comment': comment,
        for (int i = 0; i < images.length; i++)
          'images[$i]': await MultipartFile.fromFile(
            images[i],
            filename: images[i].split('/').last,
          ),
      });

      await client.post<Map<String, dynamic>>(
        '${AuthPath.stylistAppointment}/$id/proof',
        data: formData,
      );
      return ApiResult.success(
        data: SimpleResponse.fromJson({}),
      );
    });
  }

  @override
  Future<ApiResult<LoginResponse>> loginWithGoogle({
    required String accessToken,
    required String role,
    required String device,
  }) {
    return run(() async {
      final client = getIt<HttpService>().client(requireAuth: false);
      final result = await client.post<Map<String, dynamic>>(
        AuthPath.loginWithGoogle,
        data: {
          'access_token': accessToken,
          'role': role,
          'device_name': device,
        },
      );

      return ApiResult.success(data: LoginResponse.fromJson(result.data!));
    });
  }

  @override
  Future<ApiResult<int>> getUnreadNotificationsCount() {
    return run(() async {
      // Polled-style read: no retries (the next refresh is the retry).
      final response = await _pollingClient().get<Object?>(
        '${AuthPath.user}/notifications/unread-count',
      );
      final body = response.data;
      final data = body is Map ? body['data'] : null;
      final raw = data is Map ? data['unread_count'] : null;
      final count = raw is num ? raw.toInt() : int.tryParse('$raw');
      if (count == null || count < 0) {
        throw StateError('Unread count missing from the response');
      }
      return ApiResult.success(data: count);
    });
  }

  @override
  Future<ApiResult<SimpleResponse>> markAllNotificationsAsRead() {
    return run(() async {
      await getIt<HttpService>().client().post<Object?>(
            '${AuthPath.user}/notifications/read-all',
          );
      return ApiResult.success(data: SimpleResponse.fromJson({}));
    });
  }

  @override
  Future<ApiResult<SimpleResponse>> markNotificationAsRead(
    String notificationId,
  ) async {
    return run(() async {
      final client = getIt<HttpService>().client();
      await client.post<Map<String, dynamic>>(
        '${AuthPath.user}/notifications/$notificationId/read',
      );
      return ApiResult.success(
        data: SimpleResponse.fromJson({}),
      );
    });
  }

  @override
  Future<ApiResult<SimpleResponse>> updateCustomerBillingInfo({
    required String name,
    required String email,
    required String city,
    required String zipCode,
    required String location,
  }) {
    return run(() async {
      final client = getIt<HttpService>().client();
      await client.post<Map<String, dynamic>>(
        AuthPath.customerBilling,
        queryParameters: {
          '_method': 'PATCH',
        },
        data: {
          'billing_name': name,
          'billing_email': email,
          'billing_city': city,
          'billing_zip': zipCode,
          'billing_location': location,
        },
      );
      return ApiResult.success(
        data: SimpleResponse.fromJson({}),
      );
    });
  }

  @override
  Future<ApiResult<SimpleResponse>> updateCustomerNotificationSettings(
    Notifications prefs,
  ) {
    return run(() async {
      final client = getIt<HttpService>().client();
      await client.post<Map<String, dynamic>>(
        AuthPath.customerNotificationSettings,
        queryParameters: {
          '_method': 'PATCH',
        },
        data: prefs.toJson()
          ..remove('updatedAt')
          ..remove('createdAt')
          ..remove('_id')
          ..remove('user_id'),
      );
      return ApiResult.success(
        data: SimpleResponse.fromJson({}),
      );
    });
  }

  @override
  Future<ApiResult<SimpleResponse>> updateCustomerPreferences(
    Preferences prefs,
  ) {
    return run(() async {
      final client = getIt<HttpService>().client();
      await client.post<Map<String, dynamic>>(
        AuthPath.customerPreferences,
        queryParameters: {
          '_method': 'PATCH',
        },
        data: prefs.toJson()
          ..remove('updatedAt')
          ..remove('createdAt')
          ..remove('_id')
          ..remove('user_id'),
      );
      return ApiResult.success(
        data: SimpleResponse.fromJson({}),
      );
    });
  }

  // ---------------------------------------------------------------------------
  // Payment Request methods
  // ---------------------------------------------------------------------------

  /// Builds the `POST /payment-requests` body.
  ///
  /// `appointment_id` is **optional** on the backend: a payment request for an
  /// additional service that isn't tied to a booking is valid. Following this
  /// file's existing convention for nullable fields (`description`,
  /// `expires_in_hours`), the key is *omitted* rather than sent as an explicit
  /// null when no appointment was chosen.
  ///
  /// Exposed for tests so the omit-vs-null contract is pinned without going
  /// through Dio.
  @visibleForTesting
  static Map<String, dynamic> buildCreatePaymentRequestBody({
    required int recipientId,
    required String title,
    required List<Map<String, dynamic>> items,
    String? description,
    int? appointmentId,
    int? expiresInHours,
  }) =>
      {
        'recipient_id': recipientId,
        'title': title,
        if (description != null) 'description': description,
        'items': items,
        if (appointmentId != null) 'appointment_id': appointmentId,
        if (expiresInHours != null) 'expires_in_hours': expiresInHours,
      };

  @override
  Future<ApiResult<PaymentRequest>> createPaymentRequest({
    required int recipientId,
    required String title,
    required List<Map<String, dynamic>> items,
    String? description,
    int? appointmentId,
    int? expiresInHours,
  }) {
    return run(() async {
      final client = getIt<HttpService>().client();
      final response = await client.post<Map<String, dynamic>>(
        AuthPath.paymentRequests,
        data: buildCreatePaymentRequestBody(
          recipientId: recipientId,
          title: title,
          items: items,
          description: description,
          appointmentId: appointmentId,
          expiresInHours: expiresInHours,
        ),
      );
      return ApiResult.success(
        data: PaymentRequest.fromJson(
          response.data!['data'] as Map<String, dynamic>,
        ),
      );
    });
  }

  @override
  Future<ApiResult<PaymentRequest>> getPaymentRequest(int id) {
    return run(() async {
      final client = _clientWithRetry();
      final response = await client.get<Map<String, dynamic>>(
        '${AuthPath.paymentRequests}/$id',
      );
      return ApiResult.success(
        data: PaymentRequest.fromJson(
          response.data!['data'] as Map<String, dynamic>,
        ),
      );
    });
  }

  /// `POST /payment-requests/{id}/pay` with no body — the backend's wallet
  /// payment. Card payments top up the wallet first; this endpoint is never
  /// called with `payment_method: card`.
  @override
  Future<ApiResult<PaymentRequestPayResult>> payPaymentRequest(int id) {
    return run(() async {
      final client = getIt<HttpService>().client();
      final response = await client.post<Map<String, dynamic>>(
        '${AuthPath.paymentRequests}/$id/pay',
      );
      return ApiResult.success(
        data: PaymentRequestPayResult.fromJson(response.data!),
      );
    });
  }

  /// Native card checkout for a payment request. Laravel reuses a pending
  /// attempt's checkout rather than opening a second one.
  @override
  Future<ApiResult<PaymentRequestCardCheckout>> startPaymentRequestCardCheckout(
    int id,
  ) {
    return run(() async {
      final client = getIt<HttpService>().client();
      peachLog('POST ${AuthPath.paymentRequests}/$id/pay method=card');
      final response = await client.post<Map<String, dynamic>>(
        '${AuthPath.paymentRequests}/$id/pay',
        data: {'payment_method': 'card'},
      );
      final checkout = PaymentRequestCardCheckout.fromJson(response.data!);
      // Shape only: never the redirect URL or checkout id.
      peachLog('POST ${AuthPath.paymentRequests}/$id/pay -> '
          'HTTP ${response.statusCode} payment=${checkout.paymentId ?? 'none'} '
          'reused=${checkout.reused} '
          'hasRedirect=${checkout.redirectUrl?.isNotEmpty ?? false}');
      return ApiResult.success(data: checkout);
    });
  }

  @override
  Future<ApiResult<PaymentRequestCardPaymentStatus>>
      getPaymentRequestCardPaymentStatus(int id, String paymentId) {
    return run(() async {
      final client = getIt<HttpService>().client();
      final path = '${AuthPath.paymentRequests}/$id/payments/$paymentId/status';
      final response = await client.get<Map<String, dynamic>>(path);
      final status = PaymentRequestCardPaymentStatus.fromJson(response.data!);
      peachLog('GET $path -> HTTP ${response.statusCode} '
          'status=${status.paymentStatus ?? 'none'} paid=${status.paid}');
      return ApiResult.success(data: status);
    });
  }

  @override
  Future<ApiResult<PaymentRequest>> respondToPaymentRequest(
    int id,
    String action,
  ) {
    return run(() async {
      final client = getIt<HttpService>().client();
      final response = await client.post<Map<String, dynamic>>(
        '${AuthPath.paymentRequests}/$id/$action',
      );
      return ApiResult.success(
        data: PaymentRequest.fromJson(
          response.data!['data'] as Map<String, dynamic>,
        ),
      );
    });
  }

  // ---------------------------------------------------------------------------
  // Appointment lifecycle v2 (SAFETY_ARCHITECTURE.md §4). Responses that
  // carry an AppointmentResource are `{data: {...}}`; a bare object is read
  // too. Nothing here logs a code or a response body.
  // ---------------------------------------------------------------------------

  /// The appointment object of a `{data: AppointmentResource}` response (or
  /// a bare one); null when the body has none.
  static Map<String, dynamic>? appointmentPayload(Object? body) {
    if (body is! Map<String, dynamic>) return null;
    final data = body['data'];
    if (data is Map<String, dynamic> && data.containsKey('id')) return data;
    return body.containsKey('id') ? body : null;
  }

  static CustomerAppointment? _customerAppointmentOrNull(Object? body) {
    final json = appointmentPayload(body);
    return json == null ? null : CustomerAppointment.fromJson(json);
  }

  static StylistAppointment? _stylistAppointmentOrNull(Object? body) {
    final json = appointmentPayload(body);
    return json == null ? null : StylistAppointment.fromJson(json);
  }

  @override
  Future<ApiResult<MeetupCode>> issueMeetupCode(String appointmentId) {
    return run(() async {
      final client = getIt<HttpService>().client();
      final response = await client.post<Map<String, dynamic>>(
        '${AuthPath.customerAppointment}/$appointmentId/meetup-code',
      );
      final code = MeetupCode.tryParse(response.data);
      if (code == null) {
        throw const FormatException('meet-up code response without a code');
      }
      return ApiResult.success(data: code);
    });
  }

  @override
  Future<ApiResult<CustomerAppointment?>> confirmMeetup(String appointmentId) {
    return run(() async {
      final client = getIt<HttpService>().client();
      final response = await client.post<Map<String, dynamic>>(
        '${AuthPath.customerAppointment}/$appointmentId/meetup/confirm',
      );
      return ApiResult.success(
        data: _customerAppointmentOrNull(response.data),
      );
    });
  }

  @override
  Future<ApiResult<CustomerAppointment?>> confirmCompletion(
    String appointmentId,
  ) {
    return run(() async {
      final client = getIt<HttpService>().client();
      final response = await client.post<Map<String, dynamic>>(
        '${AuthPath.customerAppointment}/$appointmentId/completion/confirm',
      );
      return ApiResult.success(
        data: _customerAppointmentOrNull(response.data),
      );
    });
  }

  @override
  Future<ApiResult<IssueReportResult>> reportCompletionIssue(
    String appointmentId, {
    required String type,
    required String description,
  }) {
    return run(() async {
      final client = getIt<HttpService>().client();
      final response = await client.post<Map<String, dynamic>>(
        '${AuthPath.customerAppointment}/$appointmentId/completion/report-issue',
        data: {'type': type, 'description': description},
      );
      return ApiResult.success(
        data: IssueReportResult.fromJson(response.data),
      );
    });
  }

  @override
  Future<ApiResult<SimpleResponse>> requestReschedule(
    String appointmentId, {
    required String newDate,
    required String newTime,
  }) {
    return run(() async {
      final client = getIt<HttpService>().client();
      await client.patch<Map<String, dynamic>>(
        '${AuthPath.customerAppointment}/$appointmentId',
        data: {
          'verdict': 'reschedule',
          'new_date': newDate,
          'new_time': newTime,
        },
      );
      return ApiResult.success(data: SimpleResponse.fromJson({}));
    });
  }

  @override
  Future<ApiResult<StylistAppointment?>> verifyMeetupCode(
    String appointmentId, {
    required String code,
  }) {
    return run(() async {
      final client = getIt<HttpService>().client();
      final response = await client.post<Map<String, dynamic>>(
        '${AuthPath.stylistAppointment}/$appointmentId/meetup/verify',
        data: {'code': code},
      );
      return ApiResult.success(
        data: _stylistAppointmentOrNull(response.data),
      );
    });
  }

  @override
  Future<ApiResult<StylistAppointment?>> requestCompletion(
    String appointmentId,
  ) {
    return run(() async {
      final client = getIt<HttpService>().client();
      final response = await client.post<Map<String, dynamic>>(
        '${AuthPath.stylistAppointment}/$appointmentId/completion/request',
      );
      return ApiResult.success(
        data: _stylistAppointmentOrNull(response.data),
      );
    });
  }

  @override
  Future<ApiResult<StylistAppointment?>> respondReschedule(
    String appointmentId, {
    required bool accept,
  }) {
    return run(() async {
      final client = getIt<HttpService>().client();
      final response = await client.post<Map<String, dynamic>>(
        '${AuthPath.stylistAppointment}/$appointmentId/reschedule/respond',
        data: {'decision': accept ? 'accept' : 'decline'},
      );
      return ApiResult.success(
        data: _stylistAppointmentOrNull(response.data),
      );
    });
  }

  // ---------------------------------------------------------------------------
  // Identity verification (SAFETY_ARCHITECTURE.md §4)
  // ---------------------------------------------------------------------------

  @override
  Future<ApiResult<IdentityVerificationStatus>> getIdentityVerification() {
    return run(() async {
      final client = _clientWithRetry();
      final response = await client.get<Map<String, dynamic>>(
        AuthPath.identityVerification,
      );
      return ApiResult.success(
        data: IdentityVerificationStatus.fromJson(response.data),
      );
    });
  }

  @override
  Future<ApiResult<IdentityVerificationSession>> startIdentityVerification({
    required String consentVersion,
  }) {
    return run(() async {
      final client = getIt<HttpService>().client();
      final response = await client.post<Map<String, dynamic>>(
        AuthPath.identityVerificationSessions,
        data: {'consent': true, 'consent_version': consentVersion},
      );
      return ApiResult.success(
        data: IdentityVerificationSession.fromJson(response.data),
      );
    });
  }

  // ---------------------------------------------------------------------------
  // Face verification: liveness only (Laravel docs/FACE_VERIFICATION.md)
  // ---------------------------------------------------------------------------

  @override
  Future<ApiResult<FaceVerificationStatus>> getFaceVerification() {
    return run(() async {
      final client = _clientWithRetry();
      final response = await client.get<Map<String, dynamic>>(
        AuthPath.faceVerification,
      );
      return ApiResult.success(
        data: FaceVerificationStatus.fromJson(response.data),
      );
    });
  }

  @override
  Future<ApiResult<FaceVerificationSession>> startFaceVerification({
    required String consentVersion,
  }) {
    return run(() async {
      final client = getIt<HttpService>().client();
      final response = await client.post<Map<String, dynamic>>(
        AuthPath.faceVerificationSessions,
        data: {'consent': true, 'consent_version': consentVersion},
      );
      return ApiResult.success(
        data: FaceVerificationSession.fromJson(response.data),
      );
    });
  }

  @override
  Future<ApiResult<FaceVerificationResult>> completeFaceVerification({
    required String reference,
    String? signedResult,
  }) {
    return run(() async {
      final client = getIt<HttpService>().client();
      // The backend decides: it verifies [signedResult] (Veris) with the
      // provider server-side. Never logged (RedactingLogInterceptor).
      final response = await client.post<Map<String, dynamic>>(
        '${AuthPath.faceVerificationSessions}/'
        '${Uri.encodeComponent(reference)}/complete',
        data: signedResult == null ? null : {'signed_result': signedResult},
      );
      return ApiResult.success(
        data: FaceVerificationResult.fromJson(response.data),
      );
    });
  }

  @override
  Future<ApiResult<FaceVerificationResult>> cancelFaceVerification({
    required String reference,
    String? reason,
  }) {
    return run(() async {
      final client = getIt<HttpService>().client();
      final response = await client.post<Map<String, dynamic>>(
        '${AuthPath.faceVerificationSessions}/'
        '${Uri.encodeComponent(reference)}/cancel',
        data: reason == null ? null : {'reason': reason},
      );
      return ApiResult.success(
        data: FaceVerificationResult.fromJson(response.data),
      );
    });
  }

  @override
  Future<ApiResult<FaceVerificationStatus>> withdrawFaceVerification() {
    return run(() async {
      final client = getIt<HttpService>().client();
      final response = await client.delete<Map<String, dynamic>>(
        AuthPath.faceVerification,
      );
      return ApiResult.success(
        data: FaceVerificationStatus.fromJson(response.data),
      );
    });
  }
}
