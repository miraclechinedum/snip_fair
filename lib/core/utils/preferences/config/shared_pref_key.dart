class SharedPrefKey {
  /// Legacy plain-text copy of the access token (versions before secure
  /// storage). Only read to migrate it; see `AccessTokenStore`.
  static const accessToken = 'access-token';

  /// Set on the first start of this install. Its absence means a fresh
  /// install, so a Keychain token left by an uninstalled copy is wiped.
  static const installMarker = 'install-marker.v1';
  static const email = 'email';
  static const currentUser = 'current-user';
  static const platformSettings = 'platform-settings';
  static const appConfig = 'app-config';
  static const themeMode = 'theme-mode';

  /// `withdrawal_attempt.v1.<userId>`: a withdrawal attempt whose outcome is
  /// not yet resolved. Kept across logout (see `LocalKeyStorage.clearData`).
  static const pendingWithdrawalPrefix = 'withdrawal_attempt.v1.';

  /// `card_tip_attempts.v1.<customerId>`: card tips whose outcome is not yet
  /// known. Kept across logout, like [pendingWithdrawalPrefix].
  static const cardTipAttemptsPrefix = 'card_tip_attempts.v1.';
}
