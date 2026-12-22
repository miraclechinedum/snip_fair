import 'package:snip_fair/core/domain/entities/face_verification/face_verification.dart';
import 'package:snip_fair/core/domain/entities/identity_verification/identity_verification.dart';
import 'package:injectable/injectable.dart';
import 'package:snip_fair/core/domain/entities/geo_place.dart';
import 'package:snip_fair/core/network/api_result.dart';
import 'package:snip_fair/core/domain/entities/bank/bank.dart';
import 'package:snip_fair/core/domain/entities/user/user.dart';
import 'package:snip_fair/core/domain/params/schedule_params.dart';
import 'package:snip_fair/core/utils/preferences/app_preferences.dart';
import 'package:snip_fair/core/data/models/remote/simple_response.dart';
import 'package:snip_fair/core/domain/entities/work_list/work_item.dart';
import 'package:snip_fair/core/domain/entities/work_list/work_list.dart';
import 'package:snip_fair/core/data/models/remote/platform_settings.dart';
import 'package:snip_fair/core/domain/entities/dispute_list/dispute_list.dart';
import 'package:snip_fair/core/domain/entities/stylist_stats/stylist_stats.dart';
import 'package:snip_fair/core/domain/entities/work_category/work_category.dart';
import 'package:snip_fair/core/domain/entities/customer_stats/customer_stats.dart';
import 'package:snip_fair/core/domain/entities/payment_method/payment_method.dart';
import 'package:snip_fair/core/domain/entities/stylist_profile_details/social.dart';
import 'package:snip_fair/core/domain/entities/customer_wallet/customer_wallet.dart';
import 'package:snip_fair/core/domain/entities/payment_request/payment_request.dart';
import 'package:snip_fair/core/domain/entities/payment_request/payment_request_card_payment.dart';
import 'package:snip_fair/core/domain/entities/payment_request/payment_request_pay_result.dart';
import 'package:snip_fair/core/domain/entities/stylist_earnings/stylist_earnings.dart';
import 'package:snip_fair/core/domain/entities/stylist_escrow/escrow_breakdown.dart';
import 'package:snip_fair/core/domain/entities/stylist_settings/stylist_settings.dart';
import 'package:snip_fair/core/domain/entities/withdrawal/withdrawal_lookup.dart';
import 'package:snip_fair/core/domain/entities/withdrawal/withdrawal_submission.dart';
import 'package:snip_fair/core/domain/entities/chat_message_list/chat_message_list.dart';
import 'package:snip_fair/core/domain/entities/customer_profile_details/preferences.dart';
import 'package:snip_fair/core/domain/entities/notifications_list/notifications_list.dart';
import 'package:snip_fair/core/domain/entities/customer_profile_details/notifications.dart';
import 'package:snip_fair/core/data/datasources/remote/snip_fair_backend_remote_source.dart';
import 'package:snip_fair/core/domain/entities/chat_conversations_list/chat_conversation.dart';
import 'package:snip_fair/core/domain/entities/checkout_payment/checkout_payment_data.dart';
import 'package:snip_fair/core/domain/entities/checkout_payment/payment_reconciliation.dart';
import 'package:snip_fair/core/domain/entities/availability_schedule/availability_schedule.dart';
import 'package:snip_fair/core/domain/entities/stylist_profile_details/stylist_profile_details.dart';
import 'package:snip_fair/core/domain/entities/customer_profile_details/customer_profile_details.dart';
import 'package:snip_fair/core/domain/entities/customer_wallet_transaction_list/customer_wallet_transaction_list.dart';

abstract class ProfileRepository {
  Future<ApiResult<User>> getUser();
  /// Ends the session on the server. [accessToken] is the departing
  /// session's token, sent explicitly because local state is cleared first
  /// (see `AppCubit.onLogout`); without it the stored token is used.
  Future<ApiResult<SimpleResponse>> logout({String? accessToken});
  Future<ApiResult<SimpleResponse>> updatePassword({
    required String currentPassword,
    required String newPassword,
  });

  Future<ApiResult<SimpleResponse>> updateLocationConsent(bool value);

  Future<ApiResult<SimpleResponse>> updateUserLocation({
    required num latitude,
    required num longitude,
    required num accuracy,
  });

  Future<ApiResult<PlatformSettings>> getPlatformSettings();

  Future<ApiResult<SimpleResponse>> updateBusinessInfo({
    required String businessName,
    required String country,
    required String yearsOfExperience,
    required String bio,
    GeoPlace? addressPlace,
  });

  Future<ApiResult<SimpleResponse>> updateIdentityInfo({
    required String documentNumber,
    required String filePath,
    required String photoPath,
  });

  Future<ApiResult<StylistProfileDetails>> getStylistProfile();
  Future<ApiResult<CustomerProfileDetails>> getCustomerProfile();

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
  });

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
  });

  Future<ApiResult<SimpleResponse>> makePaymentMethodDefault(
    String paymentMethodId,
  );
  Future<ApiResult<SimpleResponse>> togglePaymentMethodActive(
    String paymentMethodId,
  );
  Future<ApiResult<SimpleResponse>> deletePaymentMethod(String paymentMethodId);

  Future<ApiResult<List<PaymentMethod>>> getPaymentMethods();

  Future<ApiResult<SimpleResponse>> createPaymentMethod({
    required String accountNumber,
    required String accountName,
    required String bankName,
    required String routingNumber,
  });

  Future<ApiResult<SimpleResponse>> updatePaymentMethod({
    required String paymentMethodId,
    required String accountNumber,
    required String accountName,
    required String bankName,
    required String routingNumber,
  });

  Future<ApiResult<StylistSettings>> getStylistSettings();

  Future<ApiResult<SimpleResponse>> updateStylistSettings(
    StylistSettings settings,
  );

  Future<ApiResult<SimpleResponse>> updateAvatar(
    String filePath,
  );

  Future<ApiResult<SimpleResponse>> updateBanner(
    String filePath,
  );

  Future<ApiResult<List<WorkCategory>>> fetchWorkCategories();

  Future<ApiResult<WorkList>> fetchWorks({
    String? query,
    String? categoryId,
    String? page,
    int? perPage,
  });

  Future<ApiResult<SimpleResponse>> createWork({
    required String title,
    required String categoryId,
    required String price,
    required String description,
    required String duration,
    required List<String> images,
  });

  Future<ApiResult<WorkItem>> fetchWorkById(
    String workId,
  );

  Future<ApiResult<SimpleResponse>> updateWork(
    String workId, {
    required String title,
    required String categoryId,
    required String price,
    required String description,
    required String duration,
    required List<String> images,
  });

  Future<ApiResult<SimpleResponse>> updateWorkAvailability(
    String workId, {
    required bool isAvailable,
  });

  Future<ApiResult<SimpleResponse>> deleteWork(String workId);

  Future<ApiResult<List<Bank>>> getBanks();
  Future<ApiResult<StylistStats>> getStylistStats();
  Future<ApiResult<CustomerStats>> getCustomerStats();

  Future<ApiResult<AvailabilitySchedule>> getAvailability();
  Future<ApiResult<SimpleResponse>> updateAvailability({
    bool? isAvailable,
    List<ScheduleParams>? schedules,
  });

  /// Reports genuine foreground use of the app (stylists). Only
  /// `StylistActivityReporter` calls it, when the app is in the foreground.
  Future<ApiResult<SimpleResponse>> reportStylistActivity();

  Future<ApiResult<StylistEarnings>> getEarnings();

  Future<ApiResult<EscrowBreakdown>> getStylistEscrowBreakdown();

  Future<ApiResult<SimpleResponse>> updateUser({
    bool? useLocation,
    String? address,
    GeoPlace? addressPlace,
    String? fcmToken,
  });

  Future<ApiResult<CustomerWallet>> getWallet();

  Future<ApiResult<CustomerWalletTransactionList>> getWalletTransactions({
    String? page,
    int? perPage,
  });

  Future<ApiResult<CheckoutPaymentData>> initializeWalletTopUp({
    required num amount,
  });

  Future<ApiResult<PaymentReconciliation>> reconcilePeachPayment(
    String depositId,
  );

  Future<ApiResult<List<ChatConversation>>> getChatConversations();

  Future<ApiResult<int>> getConversationsUnreadCount();

  /// [afterId]: only messages newer than that server message id.
  Future<ApiResult<ChatMessageList>> getChatMessages(
    String conversationId, {
    int? afterId,
  });

  Future<ApiResult<SimpleResponse>> sendMessage({
    required String conversationId,
    required String text,
  });

  Future<ApiResult<ChatConversation>> startConversation({
    required String recipientId,
  });

  Future<ApiResult<SimpleResponse>> markMessageAsRead({
    required String conversationId,
    required String messageId,
  });

  /// `GET /dispute/list` (cursor-paginated). [cursor] is the previous
  /// page's `next_cursor`; [perPage] is capped by the server (5–50).
  Future<ApiResult<DisputeList>> getDisputes({String? cursor, int? perPage});

  /// `POST /wallet/withdraw`. [idempotencyKey] identifies the withdrawal
  /// attempt: resend the same key (with the same details) to retry it.
  Future<ApiResult<WithdrawalSubmission>> requestPayout(
    String paymentMethodId,
    double amount, {
    required String idempotencyKey,
  });

  /// `GET /wallet/withdrawals/lookup`: what became of the withdrawal sent
  /// with [idempotencyKey]. Read-only; never sends a withdrawal.
  Future<ApiResult<WithdrawalLookup>> lookupWithdrawal(String idempotencyKey);

  Future<ApiResult<SimpleResponse>> requestAccountClosure();

  /// `GET /user/identity-verification`.
  Future<ApiResult<IdentityVerificationStatus>> getIdentityVerification();

  /// `POST /user/identity-verification/sessions` with
  /// `{consent: true, consent_version}`. 503
  /// `IDENTITY_PROVIDER_UNAVAILABLE` while no provider is configured.
  Future<ApiResult<IdentityVerificationSession>> startIdentityVerification({
    required String consentVersion,
  });

  /// `GET /user/face-verification` (liveness only; optional).
  Future<ApiResult<FaceVerificationStatus>> getFaceVerification();

  /// `POST /user/face-verification/sessions` with
  /// `{consent: true, consent_version}`: one short-lived provider token.
  /// 503 `FACE_VERIFICATION_UNAVAILABLE` while the feature is off.
  Future<ApiResult<FaceVerificationSession>> startFaceVerification({
    required String consentVersion,
  });

  /// `POST /user/face-verification/sessions/{reference}/complete`: the
  /// backend validates the check with the provider. [signedResult] is the
  /// provider SDK's signed result (Veris), passed through untouched: only the
  /// backend's server-side verification can turn it into "verified".
  Future<ApiResult<FaceVerificationResult>> completeFaceVerification({
    required String reference,
    String? signedResult,
  });

  /// `POST /user/face-verification/sessions/{reference}/cancel`: closes an
  /// unfinished session. [reason]: `user_cancelled` (default) or
  /// `liveness_not_passed` (the SDK's on-device checks failed); a reason can
  /// only ever fail the check.
  Future<ApiResult<FaceVerificationResult>> cancelFaceVerification({
    required String reference,
    String? reason,
  });

  /// `DELETE /user/face-verification`: withdraws consent.
  Future<ApiResult<FaceVerificationStatus>> withdrawFaceVerification();

  Future<ApiResult<NotificationsList>> getNotifications({
    String? page,
    int? perPage,
  });

  Future<ApiResult<SimpleResponse>> markNotificationAsRead(
    String notificationId,
  );

  /// `GET /user/notifications/unread-count`: the authoritative bell count.
  Future<ApiResult<int>> getUnreadNotificationsCount();

  /// `POST /user/notifications/read-all`.
  Future<ApiResult<SimpleResponse>> markAllNotificationsAsRead();

  Future<ApiResult<SimpleResponse>> updateCustomerBillingInfo({
    required String name,
    required String email,
    required String city,
    required String zipCode,
    required String location,
  });

  Future<ApiResult<SimpleResponse>> updateCustomerPreferences(
    Preferences prefs,
  );

  Future<ApiResult<SimpleResponse>> updateCustomerNotificationSettings(
    Notifications prefs,
  );

  Future<ApiResult<PaymentRequest>> createPaymentRequest({
    required int recipientId,
    required String title,
    required List<Map<String, dynamic>> items,
    String? description,
    int? appointmentId,
    int? expiresInHours,
  });

  Future<ApiResult<PaymentRequest>> getPaymentRequest(int id);

  Future<ApiResult<PaymentRequestPayResult>> payPaymentRequest(int id);

  /// `POST /payment-requests/{id}/pay` with `payment_method: card`: starts
  /// (or resumes) the request's native Peach card checkout. Nothing is paid.
  Future<ApiResult<PaymentRequestCardCheckout>> startPaymentRequestCardCheckout(
    int id,
  );

  /// `GET /payment-requests/{id}/payments/{paymentId}/status` (payer only).
  Future<ApiResult<PaymentRequestCardPaymentStatus>>
      getPaymentRequestCardPaymentStatus(int id, String paymentId);

  Future<ApiResult<PaymentRequest>> respondToPaymentRequest(
    int id,
    String action,
  );
}

@Injectable(as: ProfileRepository)
class ProfileRepoImpl implements ProfileRepository {
  ProfileRepoImpl(this._localKeyStorage, this._remoteSource);

  final LocalKeyStorage _localKeyStorage;
  final SnipFairBackendRemoteSource _remoteSource;

  @override
  Future<ApiResult<User>> getUser() async {
    final result = await _remoteSource.getUser();
    return result.map(
      success: (data) {
        _localKeyStorage.saveCurrentUser(data.data);
        return data;
      },
      failure: (f) => f,
    );
  }

  @override
  Future<ApiResult<SimpleResponse>> logout({String? accessToken}) =>
      // Local data is cleared by AppCubit.onLogout before this is sent.
      _remoteSource.logout(accessToken: accessToken);

  @override
  Future<ApiResult<SimpleResponse>> updatePassword({
    required String currentPassword,
    required String newPassword,
  }) =>
      _remoteSource.updatePassword(
        currentPassword: currentPassword,
        newPassword: newPassword,
      );

  @override
  Future<ApiResult<SimpleResponse>> updateLocationConsent(bool value) =>
      _remoteSource.updateLocationConsent(value);

  @override
  Future<ApiResult<SimpleResponse>> updateUserLocation({
    required num latitude,
    required num longitude,
    required num accuracy,
  }) =>
      _remoteSource.updateUserLocation(
        latitude: latitude,
        longitude: longitude,
        accuracy: accuracy,
      );

  @override
  Future<ApiResult<PlatformSettings>> getPlatformSettings() =>
      _remoteSource.getPlatformSettings();

  @override
  Future<ApiResult<SimpleResponse>> updateBusinessInfo({
    required String businessName,
    required String country,
    required String yearsOfExperience,
    required String bio,
    GeoPlace? addressPlace,
  }) =>
      _remoteSource.updateBusinessInfo(
        businessName: businessName,
        country: country,
        addressPlace: addressPlace,
        yearsOfExperience: yearsOfExperience,
        bio: bio,
      );

  @override
  Future<ApiResult<SimpleResponse>> updateIdentityInfo({
    required String documentNumber,
    required String filePath,
    required String photoPath,
  }) =>
      _remoteSource.updateIdentityInfo(
        documentNumber: documentNumber,
        filePath: filePath,
        photoPath: photoPath,
      );

  @override
  Future<ApiResult<SimpleResponse>> createPaymentMethod({
    required String accountNumber,
    required String accountName,
    required String bankName,
    required String routingNumber,
  }) =>
      _remoteSource.createPaymentMethod(
        accountNumber: accountNumber,
        accountName: accountName,
        bankName: bankName,
        routingNumber: routingNumber,
      );

  @override
  Future<ApiResult<SimpleResponse>> deletePaymentMethod(
    String paymentMethodId,
  ) =>
      _remoteSource.deletePaymentMethod(paymentMethodId);

  @override
  Future<ApiResult<List<PaymentMethod>>> getPaymentMethods() =>
      _remoteSource.getPaymentMethods();

  @override
  Future<ApiResult<StylistProfileDetails>> getStylistProfile() =>
      _remoteSource.getStylistProfile();

  @override
  Future<ApiResult<StylistSettings>> getStylistSettings() =>
      _remoteSource.getStylistSettings();

  @override
  Future<ApiResult<SimpleResponse>> makePaymentMethodDefault(
    String paymentMethodId,
  ) =>
      _remoteSource.makePaymentMethodDefault(paymentMethodId);

  @override
  Future<ApiResult<SimpleResponse>> togglePaymentMethodActive(
    String paymentMethodId,
  ) =>
      _remoteSource.togglePaymentMethodActive(paymentMethodId);

  @override
  Future<ApiResult<SimpleResponse>> updatePaymentMethod({
    required String paymentMethodId,
    required String accountNumber,
    required String accountName,
    required String bankName,
    required String routingNumber,
  }) =>
      _remoteSource.updatePaymentMethod(
        paymentMethodId: paymentMethodId,
        accountNumber: accountNumber,
        accountName: accountName,
        bankName: bankName,
        routingNumber: routingNumber,
      );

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
  }) =>
      _remoteSource.updateStylistProfile(
        businessName: businessName,
        socials: socials,
        medias: medias,
        firstName: firstName,
        lastName: lastName,
        phone: phone,
        country: country,
        addressPlace: addressPlace,
        yearsOfExperience: yearsOfExperience,
        bio: bio,
        gender: gender,
      );

  @override
  Future<ApiResult<SimpleResponse>> updateStylistSettings(
    StylistSettings settings,
  ) =>
      _remoteSource.updateStylistSettings(settings);

  @override
  Future<ApiResult<SimpleResponse>> updateAvatar(String filePath) =>
      _remoteSource.updateAvatar(filePath);

  @override
  Future<ApiResult<SimpleResponse>> updateBanner(String filePath) =>
      _remoteSource.updateBanner(filePath);

  @override
  Future<ApiResult<SimpleResponse>> createWork({
    required String title,
    required String categoryId,
    required String price,
    required String description,
    required String duration,
    required List<String> images,
  }) =>
      _remoteSource.createWork(
        title: title,
        categoryId: categoryId,
        price: price,
        description: description,
        duration: duration,
        images: images,
      );

  @override
  Future<ApiResult<SimpleResponse>> deleteWork(String workId) =>
      _remoteSource.deleteWork(workId);

  @override
  Future<ApiResult<WorkItem>> fetchWorkById(String workId) =>
      _remoteSource.fetchWorkById(workId);

  @override
  Future<ApiResult<List<WorkCategory>>> fetchWorkCategories() =>
      _remoteSource.fetchWorkCategories();

  @override
  Future<ApiResult<WorkList>> fetchWorks({
    String? query,
    String? categoryId,
    String? page,
    int? perPage,
  }) =>
      _remoteSource.fetchWorks(
        query: query,
        categoryId: categoryId,
        page: page,
        perPage: perPage,
      );

  @override
  Future<ApiResult<SimpleResponse>> updateWork(
    String workId, {
    required String title,
    required String categoryId,
    required String price,
    required String description,
    required String duration,
    required List<String> images,
  }) =>
      _remoteSource.updateWork(
        workId,
        title: title,
        categoryId: categoryId,
        price: price,
        description: description,
        duration: duration,
        images: images,
      );

  @override
  Future<ApiResult<SimpleResponse>> updateWorkAvailability(
    String workId, {
    required bool isAvailable,
  }) =>
      _remoteSource.updateWorkAvailability(workId, isAvailable: isAvailable);

  @override
  Future<ApiResult<List<Bank>>> getBanks() => _remoteSource.getBanks();

  @override
  Future<ApiResult<StylistStats>> getStylistStats() =>
      _remoteSource.getStylistStats();

  @override
  Future<ApiResult<AvailabilitySchedule>> getAvailability() =>
      _remoteSource.getAvailability();

  @override
  Future<ApiResult<SimpleResponse>> reportStylistActivity() =>
      _remoteSource.reportStylistActivity();

  @override
  Future<ApiResult<SimpleResponse>> updateAvailability({
    bool? isAvailable,
    List<ScheduleParams>? schedules,
  }) =>
      _remoteSource.updateAvailability(
        isAvailable: isAvailable,
        schedules: schedules,
      );

  @override
  Future<ApiResult<StylistEarnings>> getEarnings() =>
      _remoteSource.getEarnings();

  @override
  Future<ApiResult<EscrowBreakdown>> getStylistEscrowBreakdown() =>
      _remoteSource.getStylistEscrowBreakdown();

  @override
  Future<ApiResult<SimpleResponse>> updateUser({
    bool? useLocation,
    String? address,
    GeoPlace? addressPlace,
    String? fcmToken,
  }) =>
      _remoteSource.updateUser(
        useLocation: useLocation,
        address: address,
        addressPlace: addressPlace,
        fcmToken: fcmToken,
      );

  @override
  Future<ApiResult<CustomerProfileDetails>> getCustomerProfile() =>
      _remoteSource.getCustomerProfile();

  @override
  Future<ApiResult<CustomerStats>> getCustomerStats() =>
      _remoteSource.getCustomerStats();

  @override
  Future<ApiResult<CustomerWallet>> getWallet() => _remoteSource.getWallet();

  @override
  Future<ApiResult<CustomerWalletTransactionList>> getWalletTransactions({
    String? page,
    int? perPage = 10,
  }) =>
      _remoteSource.getWalletTransactions(
        page: page,
        perPage: perPage,
      );

  @override
  Future<ApiResult<CheckoutPaymentData>> initializeWalletTopUp({
    required num amount,
  }) =>
      _remoteSource.initializeWalletTopUp(amount: amount);

  @override
  Future<ApiResult<PaymentReconciliation>> reconcilePeachPayment(
    String depositId,
  ) =>
      _remoteSource.reconcilePeachPayment(depositId);

  @override
  Future<ApiResult<List<ChatConversation>>> getChatConversations() =>
      _remoteSource.getChatConversations();

  @override
  Future<ApiResult<int>> getConversationsUnreadCount() =>
      _remoteSource.getConversationsUnreadCount();

  @override
  Future<ApiResult<ChatMessageList>> getChatMessages(
    String conversationId, {
    int? afterId,
  }) =>
      _remoteSource.getChatMessages(conversationId, afterId: afterId);

  @override
  Future<ApiResult<SimpleResponse>> markMessageAsRead({
    required String conversationId,
    required String messageId,
  }) =>
      _remoteSource.markMessageAsRead(
        conversationId: conversationId,
        messageId: messageId,
      );

  @override
  Future<ApiResult<SimpleResponse>> sendMessage({
    required String conversationId,
    required String text,
  }) =>
      _remoteSource.sendMessage(conversationId: conversationId, text: text);

  @override
  Future<ApiResult<ChatConversation>> startConversation({
    required String recipientId,
  }) =>
      _remoteSource.startConversation(recipientId: recipientId);

  @override
  Future<ApiResult<DisputeList>> getDisputes({String? cursor, int? perPage}) =>
      _remoteSource.getDisputes(cursor: cursor, perPage: perPage);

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
    return _remoteSource.updateCustomerProfile(
      avatar: avatar,
      firstName: firstName,
      lastName: lastName,
      phone: phone,
      country: country,
      addressPlace: addressPlace,
      yearsOfExperience: yearsOfExperience,
      bio: bio,
      gender: gender,
    );
  }

  @override
  Future<ApiResult<WithdrawalSubmission>> requestPayout(
    String paymentMethodId,
    double amount, {
    required String idempotencyKey,
  }) =>
      _remoteSource.requestPayout(
        paymentMethodId,
        amount,
        idempotencyKey: idempotencyKey,
      );

  @override
  Future<ApiResult<WithdrawalLookup>> lookupWithdrawal(
    String idempotencyKey,
  ) =>
      _remoteSource.lookupWithdrawal(idempotencyKey);

  @override
  Future<ApiResult<SimpleResponse>> requestAccountClosure() =>
      _remoteSource.requestAccountClosure();

  @override
  Future<ApiResult<IdentityVerificationStatus>> getIdentityVerification() =>
      _remoteSource.getIdentityVerification();

  @override
  Future<ApiResult<IdentityVerificationSession>> startIdentityVerification({
    required String consentVersion,
  }) =>
      _remoteSource.startIdentityVerification(consentVersion: consentVersion);

  @override
  Future<ApiResult<FaceVerificationStatus>> getFaceVerification() =>
      _remoteSource.getFaceVerification();

  @override
  Future<ApiResult<FaceVerificationSession>> startFaceVerification({
    required String consentVersion,
  }) =>
      _remoteSource.startFaceVerification(consentVersion: consentVersion);

  @override
  Future<ApiResult<FaceVerificationResult>> completeFaceVerification({
    required String reference,
    String? signedResult,
  }) =>
      _remoteSource.completeFaceVerification(
        reference: reference,
        signedResult: signedResult,
      );

  @override
  Future<ApiResult<FaceVerificationResult>> cancelFaceVerification({
    required String reference,
    String? reason,
  }) =>
      _remoteSource.cancelFaceVerification(
        reference: reference,
        reason: reason,
      );

  @override
  Future<ApiResult<FaceVerificationStatus>> withdrawFaceVerification() =>
      _remoteSource.withdrawFaceVerification();

  @override
  Future<ApiResult<NotificationsList>> getNotifications({
    String? page,
    int? perPage,
  }) =>
      _remoteSource.getNotifications(
        page: page,
        perPage: perPage,
      );

  @override
  Future<ApiResult<SimpleResponse>> markNotificationAsRead(
    String notificationId,
  ) =>
      _remoteSource.markNotificationAsRead(notificationId);

  @override
  Future<ApiResult<int>> getUnreadNotificationsCount() =>
      _remoteSource.getUnreadNotificationsCount();

  @override
  Future<ApiResult<SimpleResponse>> markAllNotificationsAsRead() =>
      _remoteSource.markAllNotificationsAsRead();

  @override
  Future<ApiResult<SimpleResponse>> updateCustomerBillingInfo({
    required String name,
    required String email,
    required String city,
    required String zipCode,
    required String location,
  }) =>
      _remoteSource.updateCustomerBillingInfo(
        name: name,
        email: email,
        city: city,
        zipCode: zipCode,
        location: location,
      );

  @override
  Future<ApiResult<SimpleResponse>> updateCustomerNotificationSettings(
    Notifications prefs,
  ) =>
      _remoteSource.updateCustomerNotificationSettings(prefs);

  @override
  Future<ApiResult<SimpleResponse>> updateCustomerPreferences(
    Preferences prefs,
  ) =>
      _remoteSource.updateCustomerPreferences(prefs);

  @override
  Future<ApiResult<PaymentRequest>> createPaymentRequest({
    required int recipientId,
    required String title,
    required List<Map<String, dynamic>> items,
    String? description,
    int? appointmentId,
    int? expiresInHours,
  }) =>
      _remoteSource.createPaymentRequest(
        recipientId: recipientId,
        title: title,
        description: description,
        items: items,
        appointmentId: appointmentId,
        expiresInHours: expiresInHours,
      );

  @override
  Future<ApiResult<PaymentRequest>> getPaymentRequest(int id) =>
      _remoteSource.getPaymentRequest(id);

  @override
  Future<ApiResult<PaymentRequestPayResult>> payPaymentRequest(int id) =>
      _remoteSource.payPaymentRequest(id);

  @override
  Future<ApiResult<PaymentRequestCardCheckout>> startPaymentRequestCardCheckout(
    int id,
  ) =>
      _remoteSource.startPaymentRequestCardCheckout(id);

  @override
  Future<ApiResult<PaymentRequestCardPaymentStatus>>
      getPaymentRequestCardPaymentStatus(int id, String paymentId) =>
          _remoteSource.getPaymentRequestCardPaymentStatus(id, paymentId);

  @override
  Future<ApiResult<PaymentRequest>> respondToPaymentRequest(
    int id,
    String action,
  ) =>
      _remoteSource.respondToPaymentRequest(id, action);
}
