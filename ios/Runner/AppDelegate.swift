import UIKit
import Flutter
import AVFoundation

@main
@objc class AppDelegate: FlutterAppDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    if #available(iOS 10.0, *) {
      UNUserNotificationCenter.current().delegate = self as? UNUserNotificationCenterDelegate
    }
    GeneratedPluginRegistrant.register(with: self)
    if let registrar = self.registrar(forPlugin: "SnipfairFaceDiagnostics") {
      FaceDiagnosticsChannel.register(messenger: registrar.messenger())
    }
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }
}

/// Read-only facts for face check diagnostics (`com.snipfair.app/face_diagnostics`).
/// Never prompts for permission, never opens the camera, never touches frames.
enum FaceDiagnosticsChannel {
  static func register(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "com.snipfair.app/face_diagnostics", binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      switch call.method {
      case "cameraAuthorization":
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: result("authorized")
        case .notDetermined: result("notDetermined")
        case .denied: result("denied")
        case .restricted: result("restricted")
        @unknown default: result("unknown")
        }
      case "orientation":
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        switch scene?.interfaceOrientation {
        case .portrait: result("portrait")
        case .portraitUpsideDown: result("portraitUpsideDown")
        case .landscapeLeft: result("landscapeLeft")
        case .landscapeRight: result("landscapeRight")
        default: result("unknown")
        }
      case "openSettings":
        guard let url = URL(string: UIApplication.openSettingsURLString) else {
          result(false)
          return
        }
        UIApplication.shared.open(url) { opened in result(opened) }
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }
}
