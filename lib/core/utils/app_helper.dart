import 'dart:io';
import 'package:flutter_svg/svg.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:auto_route/auto_route.dart';
import 'package:snip_fair/gen/assets.gen.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:snip_fair/core/routing/routes.gr.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:snip_fair/core/presentation/main_screen.dart';
import 'package:snip_fair/core/presentation/theme/theme.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:snip_fair/core/presentation/cubit/app_cubit.dart';
import 'package:snip_fair/core/domain/entities/seller_details/slot.dart';
import 'package:snip_fair/core/data/models/remote/platform_settings.dart';
import 'package:snip_fair/core/presentation/widgets/payment_webview_widget.dart';
import 'package:snip_fair/core/domain/entities/checkout_payment/checkout_payment_data.dart';
import 'package:snip_fair/core/domain/entities/stylist_profile_details/profile_completeness.dart';
import 'package:snip_fair/core/domain/entities/stylist_account/stylist_account_status.dart';
// ignore_for_file: only_throw_errors, join_return_with_assignment

class AppHelper {
  AppHelper._();

  static void showAppModal(
    BuildContext context,
    Widget widget, [
    Color? backgroundColor,
  ]) {
    showModalBottomSheet(
      context: context,
      backgroundColor: backgroundColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.only(
          topLeft: Radius.circular(10),
          topRight: Radius.circular(10),
        ),
      ),
      builder: (context) => widget,
    );
  }

  static Future<T?> showAppDialog<T>(
    BuildContext context,
    Widget widget, {
    double height = 387,
    double width = 335,
    bool barrierDismissible = false,
  }) {
    return showDialog<T>(
      barrierColor: AppColors.black.withOpacity(0.8),
      context: context,
      barrierDismissible: barrierDismissible,
      builder: (context) => Dialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        insetPadding: const EdgeInsets.symmetric(horizontal: 16).r,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 16).r,
          decoration: BoxDecoration(
            color: Colors.transparent,
            borderRadius: BorderRadius.circular(16),
          ),
          height: height.h,
          width: width.w,
          child: Builder(
            builder: (context) {
              return widget;
            },
          ),
        ),
      ),
    );
  }

  static void showSnackBar(BuildContext context, {required String message}) {
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    final snackBar = SnackBar(
      behavior: SnackBarBehavior.floating,
      content: Text(
        message,
        style: AppTextStyle.body2
            .copyWith(color: Colors.white, fontWeight: FontWeight.w500),
      ),
    );
    ScaffoldMessenger.of(context).showSnackBar(snackBar);
  }

  static void copyToClipboard(BuildContext context, String value) {
    Clipboard.setData(
      ClipboardData(
        text: value,
      ),
    ).then((_) {
      showSnackBar(context, message: 'Copied to clipboard');
    });
  }

  static void showNoConnectionSnackBar(BuildContext context) {
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    final snackBar = SnackBar(
      backgroundColor: const Color.fromARGB(255, 99, 240, 104),
      behavior: SnackBarBehavior.floating,
      duration: const Duration(seconds: 3),
      content: Text(
        'No internet connection',
        style: AppTextStyle.body2.copyWith(color: Colors.white),
      ),
      action: SnackBarAction(
        label: 'Close',
        disabledTextColor: AppColors.black,
        textColor: AppColors.black,
        onPressed: () {
          ScaffoldMessenger.of(context).hideCurrentSnackBar();
        },
      ),
    );
    ScaffoldMessenger.of(context).showSnackBar(snackBar);
  }

  static Future<T?> showCustomModalBottomSheet<T>({
    required BuildContext context,
    required Widget modal,
    required bool isDarkMode,
    double radius = 12,
    bool isDrag = true,
    bool isDismissible = true,
    double paddingTop = 100,
  }) {
    return showModalBottomSheet<T>(
      isDismissible: isDismissible,
      enableDrag: isDrag,
      useRootNavigator: true,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.only(
          topLeft: Radius.circular(radius),
          topRight: Radius.circular(radius),
        ),
      ),
      isScrollControlled: true,
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height - paddingTop,
      ),
      backgroundColor: Colors.white,
      context: context,
      builder: (context) => modal,
    );
  }

  static void showAlertDialog({
    required BuildContext context,
    required Widget child,
    double radius = 16,
  }) {
    final alert = AlertDialog(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.all(
          Radius.circular(radius),
        ),
      ),
      contentPadding: const EdgeInsets.all(20),
      iconPadding: EdgeInsets.zero,
      content: child,
    );

    showDialog<void>(
      context: context,
      builder: (BuildContext context) {
        return alert;
      },
    );
  }

  static String? getAppName() {
    return 'iStudy';
  }

  static RegExp get getPhoneNumberRegex =>
      RegExp(r'^[\+]?[(]?[0-9]{3}[)]?[-\s\.]?[0-9]{3}[-\s\.]?[0-9]{4,8}\$');

  static RegExp get getBillNumberRegex => RegExp(r'(^(?:[+0]9)?[0-9]{5,19}$)');

  static RegExp get getBetNumberRegex => RegExp(r'(^(?:[+0]9)?[0-9]{8,10}$)');

  static Future<void> launchHttp(String url) async {
    if (!await launchUrl(Uri.parse(url), mode: LaunchMode.inAppWebView)) {
      throw 'Could not launch $url';
    }
  }

  static Future<void> sendMail(String address) async {
    if (!await launchUrl(Uri.parse('mailto:$address'))) {
      throw 'Could not launch $address';
    }
  }

  static String cleanAmountString(String value) {
    // check for comma as decimal separator
    final regExp = RegExp(r',[\d]{1,2}$');
    var newValue = value;
    if (regExp.hasMatch(value)) {
      newValue = value.replaceAll('.', '');
      newValue = value.replaceAll(',', '.');
    }

    newValue = value.replaceAll(RegExp(r'[^0-9\.\-]'), '');
    return newValue;
  }

  static double? parseDouble(String value, {bool zeroIsNull = false}) {
    // check for comma as decimal separator
    final regExp = RegExp(r',[\d]{1,2}$');
    var newValue = value;
    if (regExp.hasMatch(value)) {
      newValue = value.replaceAll('.', '');
      newValue = value.replaceAll(',', '.');
    }

    newValue = value.replaceAll(RegExp(r'[^0-9\.\-]'), '');

    final doubleValue = double.tryParse(newValue) ?? 0.0;

    return (doubleValue == 0 && zeroIsNull) ? null : doubleValue;
  }

  static double getHeightPagePercentage(BuildContext context, double value) {
    return MediaQuery.of(context).size.height * value;
  }

  static double getWidthPercentage(BuildContext context, double value) {
    return MediaQuery.of(context).size.height * value;
  }

  static Future<BaseDeviceInfo> getDeviceInfo() async {
    if (Platform.isAndroid) {
      return DeviceInfoPlugin().androidInfo;
    } else if (Platform.isIOS) {
      return DeviceInfoPlugin().iosInfo;
    } else {
      throw UnimplementedError();
    }
  }

  static String getGreeting() {
    final hour = DateTime.now().hour;
    if (hour < 12) {
      return 'Good morning';
    } else if (hour < 18) {
      return 'Good afternoon';
    } else {
      return 'Good evening';
    }
  }

  /// Fallback completion percentage from the legacy `profile_completeness`
  /// checklist, used only when the backend sent no `stylist_account` block.
  ///
  /// Counts the nine profile steps only: admin approval (`status_approved`)
  /// is a separate requirement, not part of profile completion, and is
  /// reported on its own. Rounded down like the backend, so 100 means every
  /// step is done.
  static int profilePercentCompletion(ProfileCompleteness profileCompleteness) {
    final steps = <bool?>[
      profileCompleteness.userBio,
      profileCompleteness.address,
      profileCompleteness.locationService,
      profileCompleteness.userAvatar,
      profileCompleteness.userBanner,
      profileCompleteness.socialLinks,
      profileCompleteness.works,
      profileCompleteness.portfolio,
      profileCompleteness.paymentMethod,
    ];
    final done = steps.where((step) => step ?? false).length;
    return done * 100 ~/ steps.length;
  }

  /// Profile completion shown everywhere (dashboard, profile and menu): the
  /// backend's `stylist_account` figure, else the legacy fallback.
  static int stylistCompletionPercent(
    ProfileCompleteness? profileCompleteness,
    StylistAccountStatus? account,
  ) {
    final fromBackend = account?.percentComplete;
    if (fromBackend != null) return fromBackend;
    if (profileCompleteness == null) return 0;
    return profilePercentCompletion(profileCompleteness);
  }

  /// Whether every required verification step is complete — per the backend
  /// when it sent `stylist_account`. Says nothing about admin approval.
  static bool isStylistVerificationComplete(
    ProfileCompleteness? profileCompleteness,
    StylistAccountStatus? account,
  ) {
    if (account != null && account.requirements.isNotEmpty) {
      return account.isVerificationComplete;
    }
    if (profileCompleteness == null) return false;
    return profilePercentCompletion(profileCompleteness) == 100;
  }

  static bool isStylistProfileComplete(
    ProfileCompleteness profileCompleteness,
  ) {
    return profilePercentCompletion(profileCompleteness) == 100;
  }

  static bool isStylist(BuildContext context) {
    final user = context.read<AppCubit>().state;
    return user.isStylist;
  }

  static String initialsFromName(String firstName, String lastName) {
    return (firstName.isNotEmpty ? firstName[0] : '') +
        (lastName.isNotEmpty ? lastName[0] : '');
  }

  static void unfocus(BuildContext context) =>
      WidgetsBinding.instance.focusManager.primaryFocus?.unfocus();

  static PlatformSettings appSettings(BuildContext context) {
    return context.read<AppCubit>().state.platformSettings ??
        PlatformSettings();
  }

  static Future<bool> showPaymentDialog(
    BuildContext context,
    CheckoutPaymentData paymentData,
  ) async {
    // Show payment widget as a modal dialog
    final result = await showPaymentWebView(
      context: context,
      paymentData: paymentData,
      title: 'Complete Payment',
    );

    // The checkout UI is not authoritative. Callers reconcile with Laravel.
    return result ?? false;
  }

  /// Alternative usage: Navigate to a full screen payment page
  // ignore: unused_element
  static void navigateToPaymentScreen(
    BuildContext context,
    CheckoutPaymentData paymentData,
  ) {
    Navigator.of(context)
        .push(
      MaterialPageRoute<bool>(
        builder: (context) => PaymentWebViewWidget(
          paymentData: paymentData,
          onResult: (success) {
            Navigator.of(context).pop(success);
          },
        ),
      ),
    )
        .then((result) {
      if (context.mounted && result != null) {
        // Handle payment result
        final message = result ? 'Payment successful!' : 'Payment cancelled!';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(message)),
        );
      }
    });
  }

  static bool isSameDate(DateTime dateTime, DateTime date) {
    return dateTime.year == date.year &&
        dateTime.month == date.month &&
        dateTime.day == date.day;
  }

  static String monthName(int month) {
    switch (month) {
      case 1:
        return 'January';
      case 2:
        return 'February';
      case 3:
        return 'March';
      case 4:
        return 'April';
      case 5:
        return 'May';
      case 6:
        return 'June';
      case 7:
        return 'July';
      case 8:
        return 'August';
      case 9:
        return 'September';
      case 10:
        return 'October';
      case 11:
        return 'November';
      case 12:
        return 'December';
      default:
        return '';
    }
  }

  static String dayOfWeekFromDate(DateTime date) {
    switch (date.weekday) {
      case DateTime.monday:
        return 'Monday';
      case DateTime.tuesday:
        return 'Tuesday';
      case DateTime.wednesday:
        return 'Wednesday';
      case DateTime.thursday:
        return 'Thursday';
      case DateTime.friday:
        return 'Friday';
      case DateTime.saturday:
        return 'Saturday';
      case DateTime.sunday:
        return 'Sunday';
      default:
        return '';
    }
  }

  static void showImagePreview(BuildContext context, {String? imageUrl}) {
    if (imageUrl == null || imageUrl.isEmpty) return;

    showDialog<void>(
      context: context,
      builder: (context) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.all(16),
        child: GestureDetector(
          onTap: () => Navigator.of(context).pop(),
          child: InteractiveViewer(
            child: CachedNetworkImage(
              imageUrl: imageUrl,
              fit: BoxFit.contain,
              progressIndicatorBuilder: (context, child, loadingProgress) {
                return Center(
                  child: CircularProgressIndicator(
                    value: loadingProgress.totalSize != null
                        ? (loadingProgress.progress ?? 0) /
                            loadingProgress.totalSize!
                        : null,
                    valueColor:
                        const AlwaysStoppedAnimation<Color>(Colors.white),
                  ),
                );
              },
              errorWidget: (context, error, stackTrace) {
                return ColoredBox(
                  color: Colors.grey.shade200,
                  child: Center(child: SvgPicture.asset(Assets.images.logo)),
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  static bool isAppointmentUpcoming(String date) {
    final appointmentDate = DateTime.tryParse(date);
    if (appointmentDate == null) return false;

    final now = DateTime.now();
    return appointmentDate.isAfter(now);
  }

  /// Checks profile completeness and guides the user to complete missing steps
  /// Returns true if profile is complete, false if there are steps to complete
  static bool checkAndNavigateProfileCompletion(
    BuildContext context,
    ProfileCompleteness profileCompleteness, {
    bool showSnackbar = true,
  }) {
    // Check each step in order of importance and navigate to the first incomplete one

    if (!(profileCompleteness.userBio ?? false)) {
      context.router.push(const SellerPersonalDetailsRoute());
      return false;
    }
    if (!(profileCompleteness.address ?? false)) {
      context.router.push(const SellerPersonalDetailsRoute());
      return false;
    }
    if (!(profileCompleteness.locationService ?? false)) {
      context.router
          .push(SellerAvailabilityScheduleRoute(goToLocationSettings: true));
      return false;
    }
    if (!(profileCompleteness.userAvatar ?? false)) {
      if (showSnackbar) {
        showSnackBar(context, message: 'Please upload a profile picture');
      }
      if (context.router.current.name == SellerProfileVerificationRoute.name) {
        return false;
      }
      context.router.push(const SellerProfileManagementRoute());
      return false;
    }
    if (!(profileCompleteness.userBanner ?? false)) {
      if (showSnackbar) {
        showSnackBar(context, message: 'Please upload a banner image');
      }
      return false;
    }
    if (!(profileCompleteness.portfolio ?? false)) {
      if (showSnackbar) {
        showSnackBar(context, message: 'Please add portfolio items');
      }
      context.router.push(const SellerPortfolioRoute());
      return false;
    }
    if (!(profileCompleteness.socialLinks ?? false)) {
      if (showSnackbar) {
        showSnackBar(context, message: 'Please add social links');
      }
      context.router.push(const SellerProfileVerificationRoute());
      return false;
    }
    if (!(profileCompleteness.paymentMethod ?? false)) {
      if (showSnackbar) {
        showSnackBar(context, message: 'Please add a payment method');
      }
      context.router.push(const SellerPaymentMethodsRoute());
      return false;
    }
    if (!(profileCompleteness.works ?? false)) {
      if (showSnackbar) {
        showSnackBar(context, message: 'Please upload your past works');
      }
      context.router.push(const SellerProfileVerificationRoute());
      return false;
    }
    // if (!(profileCompleteness.statusApproved ?? false)) {
    //   onNavigate(const SellerProfileVerificationRoute());
    //   return false;
    // }

    if (showSnackbar) {
      showSnackBar(
        context,
        message: '✓ Profile setup is 100% complete! Await verification.',
      );
    }

    return true;
  }

  /// Returns the next incomplete step info without navigation
  static ProfileStepInfo? getNextIncompleteStep(
    ProfileCompleteness profileCompleteness,
  ) {
    if (!(profileCompleteness.userBio ?? false)) {
      return ProfileStepInfo(
        title: 'Add Bio',
        description: 'Tell clients about yourself and your expertise',
        route: const SellerPersonalDetailsRoute(),
        priority: 1,
      );
    }

    if (!(profileCompleteness.address ?? false)) {
      return ProfileStepInfo(
        title: 'Add Address',
        description: 'Provide your business address',
        route: const SellerPersonalDetailsRoute(),
        priority: 2,
      );
    }

    if (!(profileCompleteness.locationService ?? false)) {
      return ProfileStepInfo(
        title: 'Set Location Service',
        description: 'Enable location services for your business',
        route: const SellerPersonalDetailsRoute(),
        priority: 3,
      );
    }

    if (!(profileCompleteness.userAvatar ?? false)) {
      return ProfileStepInfo(
        title: 'Upload Profile Picture',
        description: 'Add a professional profile photo',
        route: const SellerProfileManagementRoute(),
        priority: 4,
      );
    }

    if (!(profileCompleteness.userBanner ?? false)) {
      return ProfileStepInfo(
        title: 'Upload Banner Image',
        description: 'Add a banner image to your profile',
        route: const SellerProfileManagementRoute(),
        priority: 5,
      );
    }

    if (!(profileCompleteness.portfolio ?? false)) {
      return ProfileStepInfo(
        title: 'Add Portfolio',
        description: 'Showcase your best work',
        route: const SellerPortfolioRoute(),
        priority: 6,
      );
    }

    if (!(profileCompleteness.socialLinks ?? false)) {
      return ProfileStepInfo(
        title: 'Add Social Links',
        description: 'Connect your social media accounts',
        route: const SellerProfileVerificationRoute(),
        priority: 7,
      );
    }

    if (!(profileCompleteness.paymentMethod ?? false)) {
      return ProfileStepInfo(
        title: 'Add Payment Method',
        description: 'Set up how you want to receive payments',
        route: const SellerPaymentMethodsRoute(),
        priority: 8,
      );
    }

    if (!(profileCompleteness.works ?? false)) {
      return ProfileStepInfo(
        title: 'Upload Past Works',
        description: 'Upload your past works and projects',
        route: const SellerProfileVerificationRoute(),
        priority: 9,
      );
    }

    // if (!(profileCompleteness.statusApproved ?? false)) {
    //   return ProfileStepInfo(
    //     title: 'Complete Verification',
    //     description: 'Verify your profile to start accepting bookings',
    //     route: const SellerProfileVerificationRoute(),
    //     priority: 10,
    //   );
    // }

    return null; // Profile is complete
  }

  static String timeOfDayToString(BuildContext context, TimeOfDay timeOfDay) {
    final localizations = MaterialLocalizations.of(context);

    return localizations.formatTimeOfDay(timeOfDay);
  }

  /// Gets all incomplete steps
  static List<ProfileStepInfo> getAllIncompleteSteps(
    ProfileCompleteness profileCompleteness,
  ) {
    final steps = <ProfileStepInfo>[];

    if (!(profileCompleteness.userBio ?? false)) {
      steps.add(
        ProfileStepInfo(
          title: 'Add Bio',
          description: 'Tell clients about yourself and your expertise',
          route: const SellerPersonalDetailsRoute(),
          priority: 1,
        ),
      );
    }

    if (!(profileCompleteness.address ?? false)) {
      steps.add(
        ProfileStepInfo(
          title: 'Add Address',
          description: 'Provide your business address',
          route: const SellerPersonalDetailsRoute(),
          priority: 2,
        ),
      );
    }

    if (!(profileCompleteness.locationService ?? false)) {
      steps.add(
        ProfileStepInfo(
          title: 'Set Location Service',
          description: 'Enable location services for your business',
          route: const SellerPersonalDetailsRoute(),
          priority: 3,
        ),
      );
    }

    if (!(profileCompleteness.userAvatar ?? false)) {
      steps.add(
        ProfileStepInfo(
          title: 'Upload Profile Picture',
          description: 'Add a professional profile photo',
          route: const SellerProfileManagementRoute(),
          priority: 4,
        ),
      );
    }

    if (!(profileCompleteness.userBanner ?? false)) {
      steps.add(
        ProfileStepInfo(
          title: 'Upload Banner Image',
          description: 'Add a banner image to your profile',
          route: const SellerProfileManagementRoute(),
          priority: 5,
        ),
      );
    }

    if (!(profileCompleteness.portfolio ?? false)) {
      steps.add(
        ProfileStepInfo(
          title: 'Add Portfolio',
          description: 'Showcase your best work',
          route: const SellerPortfolioRoute(),
          priority: 6,
        ),
      );
    }

    if (!(profileCompleteness.socialLinks ?? false)) {
      steps.add(
        ProfileStepInfo(
          title: 'Add Social Links',
          description: 'Connect your social media accounts',
          route: const SellerProfileVerificationRoute(),
          priority: 7,
        ),
      );
    }

    if (!(profileCompleteness.paymentMethod ?? false)) {
      steps.add(
        ProfileStepInfo(
          title: 'Add Payment Method',
          description: 'Set up how you want to receive payments',
          route: const SellerPaymentMethodsRoute(),
          priority: 8,
        ),
      );
    }

    if (!(profileCompleteness.works ?? false)) {
      steps.add(
        ProfileStepInfo(
          title: 'Upload Past Works',
          description: 'Upload your past works and projects',
          route: const SellerProfileVerificationRoute(),
          priority: 9,
        ),
      );
    }

    return steps;
  }

  static String fromStartToEndTimeFromSlots(
    BuildContext context,
    List<Slot> slots,
  ) {
    if (slots.isEmpty) return '';
    final startTimes =
        slots.map((slot) => slot.from).whereType<String>().toList();
    final endTimes = slots.map((slot) => slot.to).whereType<String>().toList();

    if (startTimes.isEmpty || endTimes.isEmpty) return '';

    // Parse times and find earliest start and latest end
    final parsedStartTimes = startTimes
        .map(
          (time) => TimeOfDay(
            hour: int.parse(time.split(':')[0]),
            minute: int.parse(time.split(':')[1]),
          ),
        )
        .toList();

    final parsedEndTimes = endTimes
        .map(
          (time) => TimeOfDay(
            hour: int.parse(time.split(':')[0]),
            minute: int.parse(time.split(':')[1]),
          ),
        )
        .toList();

    // Find earliest start time
    var earliestStart = parsedStartTimes.first;
    for (final time in parsedStartTimes) {
      if (time.hour < earliestStart.hour ||
          (time.hour == earliestStart.hour &&
              time.minute < earliestStart.minute)) {
        earliestStart = time;
      }
    }

    // Find latest end time
    var latestEnd = parsedEndTimes.first;
    for (final time in parsedEndTimes) {
      if (time.hour > latestEnd.hour ||
          (time.hour == latestEnd.hour && time.minute > latestEnd.minute)) {
        latestEnd = time;
      }
    }

    final startStr = timeOfDayToString(context, earliestStart);
    final endStr = timeOfDayToString(context, latestEnd);

    return '$startStr - $endStr';
  }

  /// Shows the authentication required bottom sheet when guest users try to
  /// perform protected actions like liking, commenting, or booking appointments.
  ///
  /// Example usage:
  /// ```dart
  /// AuthenticationHelpers.showAuthenticationRequired(
  ///   context,
  ///   title: 'Like this stylist',
  ///   subtitle: 'Create an account or sign in to like stylists and save your favorites.',
  ///   onLogin: () {
  ///     // Optional: handle login selection
  ///   },
  ///   onSignup: () {
  ///     // Optional: handle signup selection
  ///   },
  /// );
  /// ```
  static Future<String?> showAuthenticationRequired(
    BuildContext context, {
    String? title,
    String? subtitle,
    VoidCallback? onLogin,
    VoidCallback? onSignup,
    IconData? icon,
  }) {
    return AuthenticationRequiredBottomSheet.show(
      context,
      title: title,
      subtitle: subtitle,
      onLogin: onLogin,
      onSignup: onSignup,
      icon: icon,
    );
  }

  /// Checks if user is authenticated and shows the auth sheet if not.
  /// Returns true if authenticated, false if not authenticated.
  ///
  /// Example usage:
  /// ```dart
  /// if (!await AuthenticationHelpers.checkAuthenticationRequired(
  ///   context,
  ///   isAuthenticated: appState.status == AuthStatus.authenticated,
  /// )) {
  ///   return; // User is not authenticated, sheet was shown
  /// }
  /// // Proceed with protected action
  /// ```
  static Future<bool> checkAuthenticationRequired(
    BuildContext context, {
    required bool isAuthenticated,
    String? title,
    String? subtitle,
    VoidCallback? onLogin,
    VoidCallback? onSignup,
    IconData? icon,
  }) async {
    if (!isAuthenticated) {
      await showAuthenticationRequired(
        context,
        title: title,
        subtitle: subtitle,
        onLogin: onLogin,
        onSignup: onSignup,
        icon: icon,
      );
      return false;
    }
    return true;
  }
}

/// Profile completion step information
class ProfileStepInfo {
  ProfileStepInfo({
    required this.title,
    required this.description,
    required this.route,
    required this.priority,
  });
  final String title;
  final String description;
  final PageRouteInfo route;
  final int priority;
}
