// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format width=80

// **************************************************************************
// InjectableConfigGenerator
// **************************************************************************

// ignore_for_file: type=lint
// coverage:ignore-file

// ignore_for_file: no_leading_underscores_for_library_prefixes
import 'package:get_it/get_it.dart' as _i174;
import 'package:injectable/injectable.dart' as _i526;
import 'package:shared_preferences/shared_preferences.dart' as _i460;

import '../../features/account/change_password/cubit/change_password_cubit.dart'
    as _i902;
import '../../features/account/customer/billing_info/cubit/customer_billing_info_cubit.dart'
    as _i18;
import '../../features/account/customer/notification_settings/cubit/customer_notif_settings_cubit.dart'
    as _i818;
import '../../features/account/customer/personal_details/cubit/customer_personal_details_cubit.dart'
    as _i34;
import '../../features/account/customer/preferences/cubit/customer_prefs_settings_cubit.dart'
    as _i475;
import '../../features/account/customer/profile_management/cubit/customer_profile_mgt_cubit.dart'
    as _i1025;
import '../../features/account/identity_verification/cubit/identity_verification_cubit.dart'
    as _i289;
import '../../features/account/seller/availability/cubit/seller_availability_schedule_cubit.dart'
    as _i735;
import '../../features/account/seller/earnings/cubit/earnings_cubit.dart'
    as _i759;
import '../../features/account/seller/payment_methods/cubit/seller_payment_methods_cubit.dart'
    as _i485;
import '../../features/account/seller/personal_details/cubit/seller_personal_details_cubit.dart'
    as _i570;
import '../../features/account/seller/profile_management/cubit/seller_profile_mgt_cubit.dart'
    as _i762;
import '../../features/account/seller/work/cubit/seller_works_cubit.dart'
    as _i159;
import '../../features/appointments/customer_appointments/cubit/customer_appointments_cubit.dart'
    as _i438;
import '../../features/appointments/lifecycle/cubit/appointment_lifecycle_cubit.dart'
    as _i291;
import '../../features/appointments/stylist_appointments/cubit/seller_appoint_mgt_cubit.dart'
    as _i329;
import '../../features/appointments/stylist_appointments/details/cubit/seller_appointment_details_cubit.dart'
    as _i368;
import '../../features/appointments/update_create_appointment/cubit/update_create_appointment_cubit.dart'
    as _i400;
import '../../features/appointments/update_create_appointment/data/card_tip_recovery.dart'
    as _i271;
import '../../features/authentication/forgot_password/cubit/forgot_password_cubit.dart'
    as _i368;
import '../../features/authentication/login/cubit/login_cubit.dart' as _i553;
import '../../features/authentication/signup/cubit/signup_cubit.dart' as _i643;
import '../../features/authentication/verify_email/cubit/verify_email_cubit.dart'
    as _i97;
import '../../features/conversations/cubit/conversations_cubit.dart' as _i42;
import '../../features/disputes/cubit/disputes_cubit.dart' as _i455;
import '../../features/explore/cubit/explore_cubit.dart' as _i561;
import '../../features/favorites/cubit/customer_favorites_cubit.dart' as _i200;
import '../../features/notifications/cubit/notifications_cubit.dart' as _i840;
import '../../features/safety/cubit/blocked_users.dart' as _i145;
import '../../features/safety/data/safety_repository.dart' as _i643;
import '../../features/safety/services/appointment_location_provider.dart'
    as _i529;
import '../../features/safety/services/appointment_location_sharing_service.dart'
    as _i29;
import '../../features/safety/services/safety_platform.dart' as _i14;
import '../../features/stylists/onboard/cubit/stylist_onboard_cubit.dart'
    as _i570;
import '../../features/stylists/search/cubit/search_cubit.dart' as _i187;
import '../../features/stylists/stylist_profile/cubit/stylist_seller_details_cubit.dart'
    as _i552;
import '../data/datasources/remote/snip_fair_backend_remote_source.dart'
    as _i637;
import '../data/models/remote/mapper/error_response_mapper.dart' as _i1015;
import '../data/repositories/appointment_repository.dart' as _i939;
import '../data/repositories/authentication_repository.dart' as _i345;
import '../data/repositories/profile_repository.dart' as _i990;
import '../errors/domain_error.dart' as _i779;
import '../errors/exception/mapper/http_request_exception_mapper.dart' as _i806;
import '../network/http_service.dart' as _i944;
import '../presentation/cubit/app_cubit.dart' as _i782;
import '../services/app_refresh_bus.dart' as _i501;
import '../services/app_refresh_coordinator.dart' as _i932;
import '../services/location_service.dart' as _i669;
import '../services/session_status_holder.dart' as _i55;
import '../services/web_session_service.dart' as _i739;
import '../utils/preferences/app_preferences.dart' as _i395;
import '../utils/preferences/withdrawal_attempt_store.dart' as _i419;
import 'register_module.dart' as _i291;

// initializes the registration of main-scope dependencies inside of GetIt
Future<_i174.GetIt> $initGetIt(
  _i174.GetIt getIt, {
  String? environment,
  _i526.EnvironmentFilter? environmentFilter,
}) async {
  final gh = _i526.GetItHelper(
    getIt,
    environment,
    environmentFilter,
  );
  final registerModule = _$RegisterModule();
  gh.factory<_i1015.ErrorResponseMapper>(() => _i1015.ErrorResponseMapper());
  await gh.factoryAsync<_i460.SharedPreferences>(
    () => registerModule.prefs,
    preResolve: true,
  );
  gh.lazySingleton<_i637.SnipFairBackendRemoteSource>(
      () => _i637.SnipFairBackendRemoteSource());
  gh.lazySingleton<_i779.GlobalDomainErrors>(
    () => _i779.GlobalDomainErrors(),
    dispose: (i) => i.dispose(),
  );
  gh.lazySingleton<_i944.HttpService>(() => _i944.HttpService());
  gh.lazySingleton<_i501.AppRefreshBus>(
    () => _i501.AppRefreshBus(),
    dispose: (i) => i.dispose(),
  );
  gh.lazySingleton<_i669.LocationService>(() => _i669.LocationService());
  gh.lazySingleton<_i55.SessionStatusHolder>(() => _i55.SessionStatusHolder());
  gh.lazySingleton<_i14.SafetyShareSheet>(() => _i14.SharePlusShareSheet());
  gh.lazySingleton<_i932.AppRefreshCoordinator>(
      () => _i932.AppRefreshCoordinator(gh<_i501.AppRefreshBus>()));
  gh.lazySingleton<_i529.AppointmentLocationProvider>(
      () => _i529.GeolocatorAppointmentLocationProvider());
  gh.lazySingleton<_i643.SafetyRepository>(() => _i643.SafetyRemoteSource());
  gh.factory<_i419.WithdrawalAttemptStore>(
      () => _i419.WithdrawalAttemptStore(gh<_i460.SharedPreferences>()));
  gh.factory<_i806.HttpRequestExceptionMapper>(
      () => _i806.HttpRequestExceptionMapper(gh<_i1015.ErrorResponseMapper>()));
  gh.lazySingleton<_i14.SafetyLauncher>(() => _i14.UrlSafetyLauncher());
  gh.factory<_i395.LocalKeyStorage>(
      () => _i395.LocalKeyStorage(gh<_i460.SharedPreferences>()));
  gh.factory<_i939.AppointmentRepository>(
      () => _i939.AppointmentRepoImpl(gh<_i637.SnipFairBackendRemoteSource>()));
  gh.factory<_i561.ExploreCubit>(
      () => _i561.ExploreCubit(gh<_i939.AppointmentRepository>()));
  gh.factory<_i200.CustomerFavoritesCubit>(
      () => _i200.CustomerFavoritesCubit(gh<_i939.AppointmentRepository>()));
  gh.factory<_i187.SearchCubit>(
      () => _i187.SearchCubit(gh<_i939.AppointmentRepository>()));
  gh.factory<_i552.StylistSellerDetailsCubit>(
      () => _i552.StylistSellerDetailsCubit(gh<_i939.AppointmentRepository>()));
  gh.lazySingleton<_i739.WebSessionService>(
      () => _i739.WebSessionService(gh<_i944.HttpService>()));
  gh.lazySingleton<_i29.AppointmentLocationSharingService>(
    () => _i29.AppointmentLocationSharingService(
      gh<_i643.SafetyRepository>(),
      gh<_i529.AppointmentLocationProvider>(),
    ),
    dispose: (i) => i.dispose(),
  );
  gh.lazySingleton<_i145.BlockedUsersStore>(
    () => _i145.BlockedUsersStore(gh<_i643.SafetyRepository>()),
    dispose: (i) => i.dispose(),
  );
  gh.factory<_i345.AuthenticationRepository>(() => _i345.AuthenticationRepoImpl(
        gh<_i395.LocalKeyStorage>(),
        gh<_i637.SnipFairBackendRemoteSource>(),
      ));
  gh.factory<_i400.UpdateCreateAppointmentCubit>(
      () => _i400.UpdateCreateAppointmentCubit(
            gh<_i939.AppointmentRepository>(),
            tipRecovery: gh<_i271.CardTipRecovery>(),
            refreshBus: gh<_i501.AppRefreshBus>(),
          ));
  gh.factory<_i990.ProfileRepository>(() => _i990.ProfileRepoImpl(
        gh<_i395.LocalKeyStorage>(),
        gh<_i637.SnipFairBackendRemoteSource>(),
      ));
  gh.factory<_i782.AppCubit>(() => _i782.AppCubit(
        gh<_i990.ProfileRepository>(),
        sessionStatus: gh<_i55.SessionStatusHolder>(),
      ));
  gh.factory<_i438.CustomerAppointmentsCubit>(
      () => _i438.CustomerAppointmentsCubit(
            gh<_i939.AppointmentRepository>(),
            refreshBus: gh<_i501.AppRefreshBus>(),
            sessionStatus: gh<_i55.SessionStatusHolder>(),
          ));
  gh.factory<_i329.SellerAppointMgtCubit>(() => _i329.SellerAppointMgtCubit(
        gh<_i939.AppointmentRepository>(),
        refreshBus: gh<_i501.AppRefreshBus>(),
        sessionStatus: gh<_i55.SessionStatusHolder>(),
      ));
  gh.factory<_i291.AppointmentLifecycleCubit>(
      () => _i291.AppointmentLifecycleCubit(
            gh<_i939.AppointmentRepository>(),
            refreshBus: gh<_i501.AppRefreshBus>(),
          ));
  gh.factory<_i368.SellerAppointmentDetailsCubit>(
      () => _i368.SellerAppointmentDetailsCubit(
            gh<_i939.AppointmentRepository>(),
            refreshBus: gh<_i501.AppRefreshBus>(),
          ));
  gh.factory<_i759.EarningsCubit>(() => _i759.EarningsCubit(
        gh<_i990.ProfileRepository>(),
        gh<_i419.WithdrawalAttemptStore>(),
        refreshBus: gh<_i501.AppRefreshBus>(),
      ));
  gh.factory<_i368.ForgotPasswordCubit>(
      () => _i368.ForgotPasswordCubit(gh<_i345.AuthenticationRepository>()));
  gh.factory<_i553.LoginCubit>(
      () => _i553.LoginCubit(gh<_i345.AuthenticationRepository>()));
  gh.factory<_i643.SignupCubit>(
      () => _i643.SignupCubit(gh<_i345.AuthenticationRepository>()));
  gh.factory<_i97.VerifyEmailCubit>(
      () => _i97.VerifyEmailCubit(gh<_i345.AuthenticationRepository>()));
  gh.factory<_i455.DisputesCubit>(() => _i455.DisputesCubit(
        gh<_i990.ProfileRepository>(),
        refreshBus: gh<_i501.AppRefreshBus>(),
      ));
  gh.factory<_i1025.CustomerProfileMgtCubit>(
      () => _i1025.CustomerProfileMgtCubit(
            gh<_i990.ProfileRepository>(),
            refreshBus: gh<_i501.AppRefreshBus>(),
            sessionStatus: gh<_i55.SessionStatusHolder>(),
          ));
  gh.factory<_i762.SellerProfileMgtCubit>(() => _i762.SellerProfileMgtCubit(
        gh<_i990.ProfileRepository>(),
        refreshBus: gh<_i501.AppRefreshBus>(),
        sessionStatus: gh<_i55.SessionStatusHolder>(),
      ));
  gh.factory<_i42.ConversationsCubit>(() => _i42.ConversationsCubit(
        gh<_i990.ProfileRepository>(),
        refreshBus: gh<_i501.AppRefreshBus>(),
        sessionStatus: gh<_i55.SessionStatusHolder>(),
      ));
  gh.factory<_i840.NotificationsCubit>(() => _i840.NotificationsCubit(
        gh<_i990.ProfileRepository>(),
        refreshBus: gh<_i501.AppRefreshBus>(),
        sessionStatus: gh<_i55.SessionStatusHolder>(),
      ));
  gh.lazySingleton<_i271.CardTipRecovery>(
      () => _i271.CardTipRecovery(gh<_i939.AppointmentRepository>()));
  gh.factory<_i902.ChangePasswordCubit>(
      () => _i902.ChangePasswordCubit(gh<_i990.ProfileRepository>()));
  gh.factory<_i18.CustomerBillingInfoCubit>(
      () => _i18.CustomerBillingInfoCubit(gh<_i990.ProfileRepository>()));
  gh.factory<_i818.CustomerNotifSettingsCubit>(
      () => _i818.CustomerNotifSettingsCubit(gh<_i990.ProfileRepository>()));
  gh.factory<_i34.CustomerPersonalDetailsCubit>(
      () => _i34.CustomerPersonalDetailsCubit(gh<_i990.ProfileRepository>()));
  gh.factory<_i475.CustomerPrefsSettingsCubit>(
      () => _i475.CustomerPrefsSettingsCubit(gh<_i990.ProfileRepository>()));
  gh.factory<_i735.SellerAvailabilityScheduleCubit>(() =>
      _i735.SellerAvailabilityScheduleCubit(gh<_i990.ProfileRepository>()));
  gh.factory<_i485.SellerPaymentMethodsCubit>(
      () => _i485.SellerPaymentMethodsCubit(gh<_i990.ProfileRepository>()));
  gh.factory<_i570.SellerPersonalDetailsCubit>(
      () => _i570.SellerPersonalDetailsCubit(gh<_i990.ProfileRepository>()));
  gh.factory<_i159.SellerWorksCubit>(
      () => _i159.SellerWorksCubit(gh<_i990.ProfileRepository>()));
  gh.factory<_i570.StylistOnboardCubit>(
      () => _i570.StylistOnboardCubit(gh<_i990.ProfileRepository>()));
  gh.factory<_i289.IdentityVerificationCubit>(
      () => _i289.IdentityVerificationCubit(
            gh<_i990.ProfileRepository>(),
            refreshBus: gh<_i501.AppRefreshBus>(),
          ));
  return getIt;
}

class _$RegisterModule extends _i291.RegisterModule {}
