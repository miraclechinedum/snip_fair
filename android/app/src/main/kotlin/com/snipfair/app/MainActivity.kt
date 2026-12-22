package com.snipfair.app

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.net.Uri
import android.os.Build
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity: FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Read-only facts for face check diagnostics. Never prompts for a
        // permission, never opens the camera, never touches frames.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.snipfair.app/face_diagnostics")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    // Android cannot tell "never asked" from "denied" without
                    // prompting: not granted is reported as notGranted.
                    "cameraAuthorization" -> result.success(
                        when {
                            // Before Android 6 permissions are granted at install.
                            Build.VERSION.SDK_INT < Build.VERSION_CODES.M -> "authorized"
                            checkSelfPermission(Manifest.permission.CAMERA) ==
                                PackageManager.PERMISSION_GRANTED -> "authorized"
                            else -> "notGranted"
                        }
                    )
                    "orientation" -> result.success(
                        when (resources.configuration.orientation) {
                            Configuration.ORIENTATION_PORTRAIT -> "portrait"
                            Configuration.ORIENTATION_LANDSCAPE -> "landscape"
                            else -> "unknown"
                        }
                    )
                    "openSettings" -> try {
                        startActivity(
                            Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.fromParts("package", packageName, null))
                                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        )
                        result.success(true)
                    } catch (e: Exception) {
                        result.success(false)
                    }
                    else -> result.notImplemented()
                }
            }
    }
}
