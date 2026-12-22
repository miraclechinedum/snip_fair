# Stylist inactivity: real-device test plan (1.0.32 build 36)

For: QA and engineers testing the stylist activity heartbeat, inactivity notices and
**Enable Availability** on real phones before the App Store / Play release.

## 1. What can be tested where

| Area | Production backend (TestFlight / Play internal build) | Development backend (development build on a phone) |
|---|---|---|
| Foreground heartbeat, background behaviour | Yes (read-only checks) | Yes |
| 7-day / 3-day / switch-off notices, push | No: needs a stylist 23+ days inactive, and production data must not be edited | Yes: set the test stylist's `last_login_at` in the **local** database only |
| Inactivity explanation, Enable Availability | Only if a real test stylist is already switched off for inactivity | Yes |
| One-time reset | **Never** before the launch date (dry run only: `php artisan stylists:reset-inactivity`) | Yes, on the local database |

Never run `stylists:disable-inactive`, the reset with `--execute`, or any data change by hand on
production for testing.

## 2. Setup

- **Builds:** iOS 1.0.32 (36) from TestFlight and Android 1.0.32 (36) from the Play internal
  track, on at least one iPhone and one Android phone. Keep one phone on build 35 for O1.
- **Accounts:** a test stylist (approved, available) and a test customer. Use test accounts, never
  a real stylist's.
- **Backend:** the new backend deployed (the heartbeat endpoint returns 404 on the old backend,
  silently).
- **Reading the result (production, read-only):** run `php artisan stylists:reset-inactivity`
  (dry run). Its table shows each approved stylist's last sign-in and **last activity**; find the
  test stylist's user id. It changes nothing.

## 3. Foreground heartbeat

| Id | Steps | Expected |
|---|---|---|
| H1 | Sign in as the test stylist (fresh install) | Last sign-in updates (as before) |
| H2 | Wait 2 h with the app closed. Open it from the home screen | Within a minute, last activity = now |
| H3 | Put it in the background and reopen it 3 times within an hour | Last activity does not change again (once an hour at most) |
| H4 | After 1 h+, bring it to the foreground | Last activity updates again |
| H5 | Open the app, then lock the phone for 2 h with a chat open | Last activity stays at the moment it was opened (nothing counted while locked or in the background) |
| H6 | Same as H5, Android, with the app in recents | Same |
| H7 | Sign in as the test customer and use the app | Nothing is recorded (stylists only) |
| H8 | Aeroplane mode, open the app, then go online and reopen | Recorded after the reopen, no error shown at any point |
| O1 | Phone on build 35: open and use the app | Last activity does **not** change (only a sign-in counts on old builds) |

## 4. Background traffic must not count

| Id | Steps | Expected |
|---|---|---|
| B1 | Leave the stylist signed in with the app in the background overnight; send them a chat message and a push | The push arrives; last activity unchanged next morning |
| B2 | iOS: background app refresh on, app suspended for hours | Last activity unchanged |
| B3 | Android: app killed from recents, push received in the background | Last activity unchanged until the app is opened |

## 5. Inactivity notices (development backend)

Make the test stylist's last activity 23, 27 and 31 days old in the **local** database, then run
`php artisan stylists:disable-inactive` locally.

| Id | Steps | Expected |
|---|---|---|
| N1 | 23 days | One push and one in-app notice: "Your profile will be hidden in 7 days", with the date; still available |
| N2 | Run the job again | Nothing new (no duplicate push or in-app notice) |
| N3 | 27 days | "…hidden in 3 days" once |
| N4 | 31 days | Availability off; "Your availability has been switched off" once |
| N5 | Tap each push | Opens the app on the stylist profile; the in-app list shows each notice once |
| N6 | 23 days, then open the app (heartbeat), then make it 27 days old relative to the old date and run the job | No 3-day notice (a new window started) |
| N7 | No push permission (denied) | In-app notice still appears; notice recorded as delivered with `no_devices` or sent |

## 6. Enable Availability

| Id | Steps | Expected |
|---|---|---|
| E1 | Stylist switched off for inactivity signs in | Dashboard shows "Your profile was hidden because of inactivity", the three explanations and **Enable Availability**; availability is still off |
| E2 | Tap **Enable Availability** | Button shows loading, then "Availability is on. Customers can find and book you again."; the notice disappears; the stylist appears in the customer's Explore/Search after refresh |
| E3 | Same, but the stylist's profile is pending approval (development backend) | A refusal message; the notice stays; availability stays off; never "can find" |
| E4 | Tap **Not now** | The ordinary "You are currently unavailable" card; kill and reopen: the explanation does not return |
| E5 | Switch off again (development backend, new inactivity) | The explanation shows again |
| E6 | Aeroplane mode, tap Enable Availability | An error message; nothing claims the profile is visible |
| E7 | Admin reactivates a deactivated test stylist | Admin sees the warning that availability stays off; the stylist gets "Your account has been reactivated"; availability is off until they enable it |

## 7. Regression (both platforms)

Customer Explore and Search list the same stylists as before; booking, wallet and earnings
screens behave as before; face verification behaves as in build 35 (the iOS Veris camera issue is
unchanged and tracked separately).
