# Veris Capture 1.4.0: physical-device verification

**Goal (priority):** prove that an existing Snipfair install that ran Veris 1.3.1 keeps its
Secure Enclave signing key after updating to 1.4.0, and that the key is now reported as
`hardware_backed: true`, without deleting the app.

Background: VerisCapture 1.3.0/1.3.1 reported `hardware_backed: false` for an existing
Secure Enclave key from the second launch on. The backend refuses that
(`VERIS_REQUIRE_HARDWARE_BACKED=true`, which stays on). Veris says 1.4.0 fixes it on iOS and Android.

**Deadline (Veris):** Thursday 17 December 2026, 18:00 WAT (17:00 UTC, 19:00 SAST). After
that, iOS apps using Capture 1.3.x will no longer install cleanly from scratch. See "Timeline".

**Never:**
- delete or uninstall the Snipfair install you are using for the update test (that test is run once);
- use a simulator or emulator as evidence (the iOS Simulator has no Secure Enclave);
- decode, screenshot, copy or paste a signed result, token, nonce or licence key;
- mark a test passed without running it on a physical device.

## 1. How `hardware_backed` is checked (without weakening anything)

The app never reads the result. It forwards the signed result (a compact JWS) to the backend.
The backend sends it to Veris `verify-result` first and uses the claims only after Veris
accepts the token. It then requires, among others, `hardware_backed === true`.

| Evidence | Meaning |
| --- | --- |
| App shows **verified**. Production log has `Face verification status changed {... "to":"verified" ...}` and no `Veris result refused` line for that attempt | Veris accepted the token **and** its `hardware_backed` claim was `true`. Only this proves `true`. |
| Log has `Veris result refused {"reason":"not_hardware_backed"}`, then `status changed {"to":"failed","reason_code":"provider_rejected"}` | The SDK reported `false`: the defect. **Stop and report to Veris.** |
| Log has another `Veris result refused` reason, or `Veris verification refused {status, reason}` | A different problem. `hardware_backed` is **unknown** for this capture (refused before that check). Not a pass. Record the reason, fix the cause, retry. |
| App says "didn't pass" | The app shows the same text for several backend reasons. Only the log line tells them apart. |

Read the production log (read-only). The lines carry reason codes and numeric ids only, never
tokens, nonces, keys, scores or face data:

```
ssh -p 21098 <prod user>@<prod host>   # see the backend runbook
grep -hE "Veris (result|verification) refused|Face verification status changed" \
  ~/snipfair.com/storage/logs/laravel*.log | tail -20
```

Correlate by time (UTC) and `verification_id`. In the evidence, record the `verification_id` and
the reason code. Do not paste `user_id`, names, emails or phone numbers.

On a failed check, the app's **Copy diagnostics** button gives app version, device, OS, Veris
plugin and native SDK version, SDK result and error code. It contains no nonce, token, key,
signed result, score or image, so it is safe to paste. A verified check shows no copy button.

## 2. Backend rules that shape the procedure

Production facts, read 2026-12-14:
- Face verification is enabled. Provider `veris`, live key, enforcement `off`.
  The face check is optional, and removing it changes nothing else for the account.
- Allowed package: **only `com.snipfair.app`**. A `.dev` or `.stg` build always ends
  `package_not_allowed`, so it cannot be used for these tests.
- **A verified account cannot start another check** (`FACE_ALREADY_VERIFIED`). Before the next
  capture, either tap **Remove face verification** (Account → Face verification; it marks the
  earlier verification revoked), or sign in as a second test stylist on the same phone. The Veris
  key belongs to the app install on that phone, not to the account.
- Rate limits per account: 5 check starts per hour and 10 per day. Withdrawals: 10 per hour.
  Plan for retries (lighting, framing).
- Use a test stylist account. A production verification is real for that account.

## 3. Which iOS build may update build 40

On the phone: TestFlight **1.0.32 (40)**, distribution-signed ("iOS Team Store Provisioning
Profile"), App ID `XLTAG9X3LN.com.snipfair.app`, VerisCaptureSDK 1.3.1.

- **Keychain / Secure Enclave access** depends on the App ID (team prefix plus bundle ID). The
  key is device-bound, not tied to the signing certificate. Build 40 claims no extra
  keychain-access-groups, so its default access group is `XLTAG9X3LN.com.snipfair.app`. Any
  `com.snipfair.app` build from team XLTAG9X3LN gets the same access group. Both SDK versions look
  up the same key tag (`com.veris.sdk.device_signing_key_v1`), and neither binary references App Attest. So 1.4.0
  should find the key 1.3.1 created. The device test is what proves it (the SDK is closed source).
- **iOS keeps keychain items when an app is deleted.** Deleting and reinstalling therefore reuses
  the old key. It is not a fresh-key test, and it destroys the update test. Do not do it.
- **The development flavor (`com.snipfair.app.dev`) cannot update build 40.** It is a different
  app and installs beside it. Only the production configurations use `com.snipfair.app`.
- **A development-signed production build (Xcode) would install over build 40 in place** (same
  bundle ID and team), and should keep the data container and keychain. It is not the path real
  users take, though:
  - it changes the profile type, push environment and `get-task-allow`, and takes the app out of
    TestFlight;
  - it must be a Release-mode build with the live key, because a Flutter debug build cannot be
    relaunched from the Home Screen after a force-close;
  - it needs the phone registered in the team's development profile. Neither known iPhone is in
    the copy cached on the build Mac, so Xcode would add it to the team account;
  - once 1.4.0 has launched against the 1.3.1 key, the clean 1.3.1 → 1.4.0 transition on that
    phone is used up.
- **Recommended: a TestFlight 1.4.0 build (1.0.32 (42) or later) installed with TestFlight's
  Update button over build 40.** Distribution-signed to distribution-signed is exactly the
  App Store update path, and it tests the build that would be submitted to the App Store.
  TestFlight needs a build number above the installed one (> 41 overall).

Producing build 42 (bump the build number, `scripts/build_production_internal.sh ios`, upload,
answer "Missing Compliance" in App Store Connect) is a separate, approved release step. Before
distributing, check that the IPA contains `VerisCaptureSDK.framework` 1.4.0 and a live key.

## 4. iOS procedure

Record "Before" evidence first (section 6). For every capture: hold the phone upright, good
light, follow the on-screen prompts, and note the time (UTC).

### Step 0: identify the phone and baseline on build 40 (do now, before 17 Dec)

1. TestFlight app → Snipfair: confirm it shows **1.0.32 (40)** installed. Record model and iOS
   version (Settings → General → About).
   Note: the iPhone 12 Pro connected to the build Mac reports **1.0.32 (41), developer-signed**,
   not TestFlight 40. Make sure you test on the phone that really has TestFlight build 40.
2. Confirm Snipfair opens **already signed in**. Settings → General → iPhone Storage → Snipfair:
   record "Documents & Data".
3. Optional, recommended: run one face check on build 40, force-close, reopen, run a second.
   Expected on 1.3.1: at least the later check fails with `not_hardware_backed`. That confirms a
   1.3.1 key exists on this phone and records the "before" state. If one verifies, remove the
   verification before the next step. Tap **Copy diagnostics** on the failure and keep the text.

### Test A: update the existing 1.3.1 install (highest priority)

1. With build 42 available in TestFlight, open TestFlight → Snipfair → tap **Update**. Do not
   tap Delete, and do not install from Xcode.
2. TestFlight shows **1.0.32 (42)**. Open Snipfair.
3. **Proof of an in-place update:** Snipfair opens **still signed in**. On a fresh install the
   app deletes any keychain token, because its install marker lives in the app's data, which
   iOS deletes with the app. Staying signed in therefore proves the data container survived.
   Also check that "Documents & Data" is still there (similar size), and that the Home Screen icon
   stayed where it was.
4. Account → Face verification → complete a capture. Expected: **verified**. The log shows
   `to: verified` and no refusal: `hardware_backed: true` with the key 1.3.1 created.
5. Force-close Snipfair (app switcher, swipe it away). Wait 10 s.
6. Reopen from the Home Screen. Tap **Remove face verification**, or sign in as the second test
   stylist. Complete another capture. Expected: **verified**, no refusal. This is the launch where
   1.3.x reported `false`.
7. Optional: restart the phone and repeat step 6.
8. Optional, strongest proof that the old key was reused rather than replaced: ask Veris Support
   whether the device key registered at the 1.4.0 licence validation is the same key registered
   under 1.3.1. Give them device model and capture times only, never tokens.

Optional A2: the iPhone 12 Pro has a developer-signed 1.3.1 install (1.0.32 (41)). Updating it
to build 42 through TestFlight (no deletion) is a second update data point, from development-signed
to distribution-signed. Same steps.

### Test B: fresh install

A true fresh-key test needs an iPhone that has **never** had `com.snipfair.app`. Neither known
test iPhone qualifies, and erasing a phone is out of scope. Use another team member's iPhone through
TestFlight, or record Test B as "not run (no fresh device)".

1. Install build 42 from TestFlight. Sign in as a test stylist (the app must ask you to sign in).
2. Complete a capture. Expected: **verified**, no refusal.
3. Force-close, reopen, then remove the verification or switch account. Capture again.
   Expected: **verified**. This is the launch 1.3.x got wrong.

## 5. Android procedure

Phone requirements: physical, Android 7 / API 24 or later, **Google Play services installed**.
Per Veris, 1.4.0 runs face detection through Play services, so phones without it (recent Huawei
models) **cannot run Capture**. Android 1.3.0 had the corresponding defect.

Android differs from iOS: **uninstalling deletes the app's Keystore key**. So:
- an update must install over the old app (`adb install -r`, or Play's Update), never by
  uninstalling first;
- a fresh install on a phone without Snipfair is a true fresh-key test.

Build source matters: an update only installs if both builds are signed with the **same
certificate**.
- If the existing install came from Google Play (internal testing), update through the same Play
  track.
- If it was sideloaded and signed with the upload key, sideload the 1.4.0 build signed with the
  same upload key.
- A mismatch fails with `INSTALL_FAILED_UPDATE_INCOMPATIBLE`. **Do not "fix" that by
  uninstalling**, because that loses the key under test.
- The 1.4.0 SDK also uses Play Integrity. If Veris checks its verdict, a sideloaded build may
  behave differently from a Play-installed one, so prefer the Play internal testing track.
  (Open question for Veris.)

Use the production application ID `com.snipfair.app`. `.dev` and `.stg` builds are refused by the
backend.

| # | Step | Expected |
| --- | --- | --- |
| C1 | Fresh: on a phone without Snipfair, install the 1.4.0 production build. Sign in as a test stylist. Capture. | **Verified**, no refusal. |
| C2 | Force-stop (Settings → Apps → Snipfair → Force stop). Reopen. Remove the verification or switch account. Capture. | **Verified**. |
| C3 | Update: start from a phone with a 1.3.0-based production build (for example 1.0.32 (37), whose AAB is archived) that has already done at least one capture. Install the 1.4.0 build **over** it (same signing). Confirm still signed in. Capture. | **Verified**, no refusal. |
| C4 | Force-stop, reopen, capture again (after removing the verification or switching account). | **Verified**. |
| C5 | (If available) a phone without Google Play services. | Capture cannot run. The app shows an error, never a pass. Record what it shows. |

## 6. Evidence per capture

Record one row per capture, in a private test log rather than a public channel:

| Field | Example / source |
| --- | --- |
| Test / step | A4 |
| Device model, OS version | Settings → About |
| Snipfair version (build) | TestFlight / Settings → Apps |
| Veris SDK version | build 40/41 = 1.3.1 (iOS), 37 = 1.3.0 (Android), 42 = 1.4.0. Copy diagnostics on a failure confirms it. |
| Install type | fresh / update (from build N, store / TestFlight / sideload) |
| In-place proof (updates) | still signed in yes/no, Documents & Data before → after |
| Force-closed before this capture | yes/no, phone restarted yes/no |
| Time (UTC) | |
| App result | verified / failed (message) / cancelled |
| `hardware_backed` | `true` (verified), `false` (`not_hardware_backed` line), `unknown` (refused earlier) |
| Backend outcome | `verification_id`, `to:`, `reason_code`, any `Veris … refused` reason |
| SDK error code | from Copy diagnostics, failures only |

## 7. Acceptance criteria

Device-tested (physical hardware only):
1. iOS, update (Test A): the existing 1.3.1 install, updated in place to 1.4.0, verifies on the
   first capture and again after a force-close. No `not_hardware_backed`.
2. iOS, fresh (Test B): verifies on the first capture and again after a force-close (or recorded
   as not run).
3. Android (C1–C4): verifies on supported hardware, fresh and after an in-place update, including
   after force-stop.
4. No capture on a 1.4.0 build ends `not_hardware_backed`.

Backend rejection behaviour, verified by automated tests rather than by attacks on production
(84 tests pass in `tests/Feature/Identity`): invalid signature, replayed nonce, used result, another
user's result, software key (`hardware_backed: false`), wrong package, stale timestamp, nonce
not fresh, sandbox results. Real production refusals of `hardware_backed: false` are on record
(2026-12-09). Do not attempt replay or tampering against production.

A failure of criterion 1 or 4 blocks the release. Send it to Veris with the evidence rows.

## 8. Timeline to the deadline (Thu 17 Dec 2026, 18:00 WAT)

1. Now: Step 0 on the build 40 phone (baseline). Confirm which phone and build.
2. Approve and produce TestFlight build 42 (1.4.0). Upload and clear "Missing Compliance".
3. Test A (and A2), Android C1–C4, and Test B if a fresh device exists.
4. If all acceptance criteria hold: submit build 42 for App Store review with time to spare.
   Review often takes about 24 h but is not guaranteed, so aim to submit no later than Tue 15 Dec
   (consider an expedited review request). Release once approved, before the deadline.
5. Ask Veris what exactly happens to a fresh 1.3.x install after the deadline (licence validation
   fails? capture refused?). Ask too about Android 1.3.0 and Play Integrity for sideloaded builds.

## Results

Fill in from section 6. "not run" until performed on a physical device.

| Test | Device / OS | Build | Result | hardware_backed | verification_id / log reason |
| --- | --- | --- | --- | --- | --- |
| Step 0 (build 40 baseline) | | 1.0.32 (40) | not run | | |
| A4 (update, 1st capture) | | | not run | | |
| A6 (after force-close) | | | not run | | |
| A2 (iPhone 12 Pro, optional) | | | not run | | |
| B2 / B3 (fresh) | | | not run | | |
| C1 / C2 (Android fresh) | | | not run | | |
| C3 / C4 (Android update) | | | not run | | |
| C5 (no Play services) | | | not run | | |
