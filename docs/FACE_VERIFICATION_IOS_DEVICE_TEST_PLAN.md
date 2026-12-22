# Face verification: physical iPhone test plan

For: QA and engineers testing face verification on real iPhones. The iOS app now runs
**VerisCapture 1.3.1** (pinned in `ios/Podfile`), Veris's official fix for the 1.3.0 iOS
orientation defect: upright frames for face detection, quality checks, liveness and the
head-turn/nod challenges, and an upright, unmirrored `faceImageBase64`. The Dart plugin stays
`veris_capture` 1.3.0. **The fix is not confirmed for Snipfair until section 2 passes on
physical iPhones.**

## 1. Setup

- **Devices:** at least one iPhone on iOS 17+ and one on iOS 15/16 (Veris needs iOS 15+).
  Ideally one Face ID model and one older model. Also one Android phone for regression.
- **Build:** a sandbox internal build on a test account for every scenario. Use a
  production build only for the final pass (section 9), because a sandbox result never
  verifies an account (`sandbox_result`).
- **Settings:** `FACE_VERIFICATION_ENFORCEMENT` stays `off` throughout. Do not change it.
- **Record for every run:** device model, iOS version, build number, scenario id, result
  and, after any unsuccessful attempt, the text from **Copy diagnostic details** (no
  photos or face data). Never screen-record the camera screen or share selfies.
- **Confirm the build carries the fix:** diagnostic details show
  `veris_native_sdk_version: 1.3.1` on iPhone (`1.3.0` on Android).
- **Plan:** on Veris's **Launch** plan the capture completes after "Hold still". Turn,
  blink and nod challenges exist only on Scale and Pro: their absence is **not** a failure.
- **Sandbox:** sandbox sessions show a **SANDBOX** badge, and a sandbox result is rejected
  by design (`sandbox_result`). Server-side verification needs the live key (production
  build, section 9). Never print, screenshot or share any API key.

## 2. Confirm the 1.3.1 fix (run first, on two or three iPhone models)

Under 1.3.0, an upright iPhone stayed on "Hold your phone upright" and timed out after about
60 s (`sdk_error_code: 4002`). With 1.3.1:

| Id | Steps | Expected (1.3.1) |
|---|---|---|
| V1 | iPhone upright, normal indoor light, face centred at eye level | Capture screen opens; `veris_native_sdk_version: 1.3.1` in diagnostics |
| V2 | Keep the phone upright | "Hold your phone upright" does **not** appear |
| V3 | Keep still | Progresses to "Hold still" within a few seconds |
| V4 | Hold still until done | Green arc completes; the SDK reports success; the app shows "Face captured. Checking the result…" |
| V5 | Returned face image | Upright and **not** mirrored. Snipfair never reads, stores or displays `faceImageBase64` (only the signed result is used), so check it where Veris shows the session's image (Veris dashboard or Veris support) or in Veris's sample app on the same phone. Record where it was checked |
| V6 | Backend result | Production build (section 9): the backend verifies the signed result and the app shows "Face verified". Sandbox build: the result is refused as `sandbox_result` by design; that still proves the capture completed and the backend received it |
| V7 | Repeat V1–V4 on each available model (e.g. a Face ID iPhone, an SE/mini, a Pro Max) | Same on each. Record model, iOS version, `capture_seconds` |

If V2 or V3 fails on a 1.3.1 build, copy the diagnostic details and send them to Veris.
After V1–V7 pass, the repeated-timeout iPhone note in the app
(`FaceVerificationCubit.iosKnownIssueNote`) can be removed.

## 3. Portrait orientation and positioning (fixed SDK)

| Id | Steps | Expected |
|---|---|---|
| P1 | Upright, eye level, centred, good light | As V1–V4 |
| P2 | Hold the phone tilted about 30° sideways | "Hold your phone upright"; disappears when straightened |
| P3 | Start with no face in view | "Position your face in the oval"; a face entering is detected |
| P4 | Very close (face beyond the oval) | "Move further away" |
| P5 | Arm's length plus (face small) | "Move closer" |
| P6 | Face at the edge of the frame | "Center your face in the oval" |
| P7 | Turn the head about 30° | "Look directly at the camera" |
| P8 | Two people in frame | "Only one face please" |
| P9 | Dim room | "Move to a brighter area" |
| P10 | Strong window behind | "Avoid harsh backlight" |
| P11 | Small screen (iPhone SE / mini) and large (Pro Max) | Oval and instructions fully visible; Snipfair screens lay out without clipping |

## 4. Liveness challenges (Scale and Pro plans only; skip on Launch)

| Id | Steps | Expected |
|---|---|---|
| L1 | Follow "Turn your head" | Passes when turning **left**; repeat the session and pass turning **right** |
| L2 | "Nod your head" | Passes on a nod; a sideways turn alone must NOT pass it (checks the axes are not swapped) |
| L3 | "Blink your eyes" | Passes on a blink |
| L4 | Ignore the challenge | Fails after the challenge timeout. The app shows "didn't pass" (a liveness result) |
| L5 | Hold a printed photo / another screen to the camera | Never verifies (static-image or spoof failure, or the backend refuses) |

## 5. Saved image and result

| Id | Steps | Expected |
|---|---|---|
| R1 | Complete a capture (sandbox) | App shows "Face captured. Checking the result…", then the backend verdict. No "verified" before the backend answers |
| R2 | Inspect the app's network calls (proxy, test build only) | Only the session reference and the signed result are sent; no image, no scores |
| R3 | Result image orientation | See V5: upright and not mirrored. Snipfair never stores or displays it |

## 6. Camera permission

| Id | Steps | Expected |
|---|---|---|
| C1 | Fresh install, start a check | The iOS prompt appears from the Veris screen; Allow → capture starts |
| C2 | Deny at the prompt | "Allow camera access in your phone settings" with **Open Settings**; not shown as a failed face check |
| C3 | Start again while denied | Same message immediately, **without** opening the camera or a provider session (diagnostics `outcome: camera_blocked`) |
| C4 | Tap Open Settings, enable Camera, return, tap Try again | Check runs |
| C5 | Screen Time camera restriction | Same as C3 (`camera_authorization: restricted`) |

## 7. Timeout, retry, background and resume

| Id | Steps | Expected |
|---|---|---|
| T1 | Leave the camera screen without a face for over 60 s | SDK ends it; app shows the timeout message with repositioning advice and **Try again**; diagnostics `sdk_session_timed_out: true` |
| T2 | Tap Try again | A new session starts (new attempt on the backend); the old one stays closed |
| T3 | Tap Continue / Try again rapidly several times | Exactly one camera screen and one backend session; one result submission |
| T4 | During capture, press Home for 10 s and return | Camera resumes or the session times out; no crash, no "verified". Record which happens |
| T5 | During capture, lock the phone, unlock | As T4 |
| T6 | Incoming call during capture | As T4 |
| T7 | Kill the app during capture, reopen | Status unverified (or the previous status); a new check can start |
| T8 | Aeroplane mode, start a check | Clear network message; no camera; Try again works once online |
| T9 | Aeroplane mode **after** capture, before the result | "We couldn't confirm the result"; never verified; retry works |

## 8. Android regression (any Android 10+ phone)

| Id | Steps | Expected |
|---|---|---|
| A1 | Upright, good light | Capture completes; guidance works as before |
| A2 | Repeat C2, C4 on Android | Permission message and Open Settings work. The pre-check never blocks on Android (it can't tell "never asked" from "denied") |
| A3 | Two timeouts in a row | Timeout message **without** the iPhone note |
| A5 | Copy diagnostic details | `veris_native_sdk_version: 1.3.0` (Android is unchanged) |
| A4 | Back button on the Veris screen | "Face check cancelled"; returns to the previous screen |

## 9. Success and failure end to end (production build, test account)

| Id | Steps | Expected |
|---|---|---|
| E1 | Complete a real check | Backend verdict "Face verified"; badge appears after the status refresh |
| E2 | Spoof attempt (photo) | Not verified; message "The check didn't pass" |
| E3 | Remove face verification | Badge gone; status unverified |

## 10. What is covered automatically

Automated (`flutter test`; no device needed):

- Mapping of every Veris error code (1001–1009, 2001–2004, 3001–3002, 4001–4003, 5001–5005)
  to app outcomes, through the real `veris_capture` Dart channel.
- Positioning guidance, timeout and permission messages; tips; Try again; Open Settings;
  Copy diagnostic details.
- Session timeouts and positioning issues are never recorded as liveness failures.
- The permission pre-check (iOS denied/restricted block; Android "not granted" does not).
- Repeated-timeout iPhone note; reset after other outcomes.
- No duplicate submissions on repeated taps; never "verified" before the backend says so.
- Diagnostics contain no nonce, token, key, signed result, scores or images.
- Layout on small, large, landscape and tablet sizes.

Needs a real device:

- Everything inside the Veris camera screen: orientation, Vision roll, the live
  instructions, challenges, the saved image, mirroring.
- Real permission prompts and Settings round trips.
- Background/resume, calls and locking during capture.
- The native diagnostics channel answers (camera authorization, orientation). Compiled,
  but only exercised on a device.
