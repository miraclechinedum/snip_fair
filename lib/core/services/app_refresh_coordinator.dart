import 'package:injectable/injectable.dart';
import 'package:snip_fair/core/services/app_refresh_bus.dart';

/// The bottom-navigation tabs of `MainScreen`.
enum AppTab { explore, search, appointments, dashboard, account }

/// The tab at [index] for the signed-in role (stylists have three tabs,
/// customers and guests four).
AppTab? appTabAt(int index, {required bool isStylist}) {
  const stylistTabs = [AppTab.dashboard, AppTab.appointments, AppTab.account];
  const customerTabs = [
    AppTab.explore,
    AppTab.search,
    AppTab.appointments,
    AppTab.account,
  ];
  final tabs = isStylist ? stylistTabs : customerTabs;
  return index >= 0 && index < tabs.length ? tabs[index] : null;
}

/// What each tab shows that can go stale. Explore and search load their own
/// content when opened.
List<RefreshTopic> topicsForTab(AppTab tab) => switch (tab) {
      AppTab.appointments => const [RefreshTopic.appointments()],
      AppTab.dashboard => const [
          RefreshTopic.dashboard(),
          RefreshTopic.appointments(),
        ],
      AppTab.account => const [
          RefreshTopic.wallet(),
          RefreshTopic.earnings(),
        ],
      AppTab.explore || AppTab.search => const <RefreshTopic>[],
    };

/// When the app refetches server data, as topics on the [AppRefreshBus]:
/// - on sign-in / session restore: everything the session shows;
/// - on resume: appointments, notifications and money, at most every 30 s;
/// - on a tab switch: that tab's data, when older than 60 s.
///
/// The live cubits decide per role whether a topic applies to them.
@LazySingleton()
class AppRefreshCoordinator {
  AppRefreshCoordinator(this._bus, {@ignoreParam DateTime Function()? clock})
      : _throttle = RefreshThrottle(clock: clock);

  final AppRefreshBus _bus;
  final RefreshThrottle _throttle;

  static const resumeMinInterval = Duration(seconds: 30);
  static const tabMaxAge = Duration(seconds: 60);
  static const _resumeKey = 'resume';

  static const sessionTopics = [
    RefreshTopic.appointments(),
    RefreshTopic.conversations(),
    RefreshTopic.notifications(),
    RefreshTopic.wallet(),
    RefreshTopic.earnings(),
  ];

  static const resumeTopics = [
    RefreshTopic.appointments(),
    RefreshTopic.notifications(),
    RefreshTopic.wallet(),
    RefreshTopic.earnings(),
    // Messages received in the background (the socket is closed there).
    RefreshTopic.conversations(),
    // Only an open disputes screen listens; nothing is fetched otherwise.
    RefreshTopic.disputes(),
  ];

  /// Sign-in, registration or a restored session.
  void onAuthenticated() {
    _throttle
      ..reset()
      ..markFresh(_resumeKey);
    for (final tab in AppTab.values) {
      _throttle.markFresh(tab);
    }
    _bus.publishAll(sessionTopics);
  }

  /// The app came back to the foreground. Returns whether it refreshed.
  bool onResume() {
    if (!_throttle.tryAcquire(_resumeKey, resumeMinInterval)) return false;
    _bus.publishAll(resumeTopics);
    return true;
  }

  /// The user switched to [tab]. Returns whether it refreshed.
  bool onTabSelected(AppTab tab) {
    final topics = topicsForTab(tab);
    if (topics.isEmpty) return false;
    if (!_throttle.tryAcquire(tab, tabMaxAge)) return false;
    _bus.publishAll(topics);
    return true;
  }

  void onSignedOut() => _throttle.reset();
}
