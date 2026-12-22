# Veris Capture iOS 1.3.0: camera orientation problem and proposed fix

> **Superseded (2026-12-09):** Veris released VerisCapture 1.3.1, the official fix for this
> defect, now pinned in `ios/Podfile`. No local patch is applied. Kept for the record.


Status: **proposal only. Nothing has been applied.** The Veris SDK licence forbids
modification ("Redistribution, reverse engineering, and modification are not
permitted"), so any change below needs Veris's written permission, or (preferably) a
fixed Veris release.

## 1. Symptom

On iPhone the Veris camera screen shows **"Hold your phone upright"** continuously, even
with a straight, centred face. After about 60 seconds the SDK ends the session with
error 4002 (`sessionTimeout`). Android is not affected.

## 2. Where it happens

Package: `veris_capture` 1.3.0 (Flutter bridge) → native pod `VerisCapture` 1.3.0
(CocoaPods trunk, `https://github.com/Veris-Lab/veris-capture-ios.git`, tag `1.3.0`).
Installed source: `ios/Pods/VerisCapture/Sources/VerisSDK/`.

| File | Line | What it does |
|---|---|---|
| `FaceCaptureViewController.swift` | 190–196 | Rotates the video-data connection to portrait: `connection.videoRotationAngle = 90` (iOS 17+) or `connection.videoOrientation = .portrait` (earlier). Pixel buffers therefore arrive **already upright** (portrait). |
| `FaceCaptureViewController.swift` | 572 | Runs Vision with `VNImageRequestHandler(cvPixelBuffer:…, orientation: .leftMirrored)`, i.e. tells Vision the buffer is **still in sensor (landscape) orientation** and must be rotated 90°. |
| `Internal/FrameSampler.swift` | 21 | Crops/samples the same buffer with `.oriented(.leftMirrored)` so Vision's boxes line up with the pixels. Feeds the brightness, sharpness and static-image checks and the LBP passive-liveness texture analysis. |
| `FaceCaptureViewController.swift` | 524 | Builds the result face image with `UIImage(…, orientation: .rightMirrored)`. Its JPEG is hashed (`faceHash`) into the signed result. |
| `CaptureCore/QualityChecker.swift` | 103 | `if abs(input.rollDeg) > maxRoll (20°) { return fail("Hold your phone upright") }`. |

The rotation is applied twice (connection + Vision), so Vision sees an upright face lying
on its side and reports roll ≈ ±90°, failing the 20° roll check on every frame.

### Evidence

Apple Vision on macOS, using the same request (`VNDetectFaceLandmarksRequest`) on upright
photos: every straight, frontal face is **roll 0°** with `.up` and **roll 90°** with
`.leftMirrored` (12 of 12 images). Reproduce with
`docs/veris_orientation_vision_probe.swift`
(`swiftc -O docs/veris_orientation_vision_probe.swift -o /tmp/probe && /tmp/probe <upright
photos…>`). On-device confirmation is still required (test plan, section 2).

### Consequences inside the SDK (same root cause)

- The quality gate never passes, so capture never completes (current symptom).
- `HumanFaceValidator` expects eyes above the mouth in Vision coordinates. On rotated
  frames this would also fail (`inverted_geometry`); it is not reached only because the
  roll check fails first.
- `ActiveLivenessEngine` measures head turn on the nose's x-offset and nod on its
  y-offset. On rotated frames the axes are swapped (a turn reads as a nod). Only matters
  once the gate passes.

## 3. Options

### Option A (recommended): remove the connection rotation

Delete lines 190–196 of `FaceCaptureViewController.swift`:

```swift
if let connection = output.connection(with: .video) {
    if #available(iOS 17.0, *) {
        connection.videoRotationAngle = 90
    } else if connection.isVideoOrientationSupported {
        connection.videoOrientation = .portrait
    }
}
```

Buffers then arrive in native sensor orientation, for which `.leftMirrored` is Apple's
standard mapping for the **front camera with the device in portrait**. All three
orientation-dependent sites (Vision, FrameSampler, result image) stay as written and
become correct together. The preview layer has its own connection and is unaffected.

- Files: 1 (`FaceCaptureViewController.swift`). Lines: −7.
- Matches what the rest of the SDK was evidently written for.

### Option B: keep the rotation, fix the three consumers

Change, consistently:

- `FaceCaptureViewController.swift:572` → `orientation: .up`
- `Internal/FrameSampler.swift:21` → `.oriented(.up)`
- `FaceCaptureViewController.swift:524` → `orientation: .up`

All three must change together. Changing only Vision would leave `FrameSampler`
sampling a different region than the face box, which would silently weaken the
static-image and passive-liveness checks.

- Files: 2. Lines: 3.
- Leaves an undocumented dependency on whether the front-camera data connection
  mirrors (see "Mirroring" below).

Neither option changes any threshold, score, challenge, signing or network behaviour.

## 4. Effects to verify on a device

| Area | Option A | Option B |
|---|---|---|
| Quality gate (roll, size, centring) | Correct orientation: passes for a straight face | Same |
| `FrameSampler` crops (static-image, LBP liveness) | Unchanged, aligned with Vision | Aligned only if both sites change together |
| HumanFaceValidator (eyes above mouth) | Correct | Correct |
| Head-turn vs nod axes | Correct | Correct |
| Left/right direction | Not used in 1.3.0: "Turn your head" with `abs(...)`, so mirroring cannot invert a challenge | Same |
| Yaw sign in signals | Same as Vision reports for `.leftMirrored` | May flip if the connection mirrors; harmless while all uses are `abs` |
| Result face image orientation | Upright (current code assumes this) | Upright; possibly unmirrored |
| `faceHash` in the signed result | Hash of a different (now correct) JPEG; opaque to Snipfair and Veris | Same |
| iOS 15/16 vs 17+ | One path for all | Two paths (`videoOrientation` / `videoRotationAngle`) to test |

**Mirroring.** `AVCaptureConnection.automaticallyAdjustsVideoMirroring` defaults to on,
so a front-camera data connection may deliver mirrored buffers. Vision detection and roll
magnitude are unaffected, and 1.3.0 uses yaw only as `abs(yaw)`. A future Veris version
with directional ("turn left") challenges would need this re-checked.

Snipfair never reads, stores or sends the face image (`faceImageBase64`). Only the
signed result goes to the backend, so image orientation has no effect on Snipfair.

## 5. How a local override could be done (only with Veris's written permission)

1. Copy the `VerisCapture` 1.3.0 pod into `ios/third_party/VerisCapture/`, apply the change,
   and point the Podfile at it (`pod 'VerisCapture', :path => 'third_party/VerisCapture'`).
   Version 1.3.0 still satisfies `veris_capture`'s `~> 1.3`. Reviewable and reproducible.
2. Or a Podfile `post_install` hook that edits `Pods/VerisCapture/...` on every
   `pod install`. Not recommended: fragile and invisible in review.

Either way: Android is untouched (separate native SDK, not affected); the Flutter bridge
needs no change; remove the override as soon as Veris ships a fix.

## 6. Questions for Veris Support

1. Is the double rotation at lines 190–196 and line 572 intended? Which fix will 1.3.x
   ship, and when?
2. Do you approve a temporary local change (Option A) until then?
3. Does `faceHash` or anything server-side depend on the result image's orientation?
4. Should `isVideoRotationAngleSupported` be checked before setting the angle on iOS 17+?
