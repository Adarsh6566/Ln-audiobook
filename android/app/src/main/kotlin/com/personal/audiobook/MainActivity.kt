package com.personal.audiobook

import android.content.Intent
import android.net.Uri
import android.os.Bundle
import android.os.PowerManager
import android.provider.Settings
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

// AudioServiceActivity shares the Flutter engine with the background audio
// service, so playback keeps going with the screen off.
//
// It also receives links shared from other apps (Chrome → Share → Audiobook)
// and hands them to Dart over the "audiobook/share" channel, and exposes the
// battery-optimisation exemption on "audiobook/system".
class MainActivity : AudioServiceActivity() {
    private var channel: MethodChannel? = null
    private var pendingShare: String? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        channel = MethodChannel(messenger, "audiobook/share")
        channel?.setMethodCallHandler { call, result ->
            if (call.method == "takeSharedText") {
                result.success(pendingShare)
                pendingShare = null
            } else {
                result.notImplemented()
            }
        }
        MethodChannel(messenger, "audiobook/system").setMethodCallHandler { call, result ->
            when (call.method) {
                "isIgnoringBatteryOptimizations" -> {
                    val power = getSystemService(POWER_SERVICE) as PowerManager
                    result.success(power.isIgnoringBatteryOptimizations(packageName))
                }
                "requestIgnoreBatteryOptimizations" -> {
                    // The system's own "Let app always run in background?" dialog.
                    startActivity(Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS,
                        Uri.parse("package:$packageName")))
                    result.success(null)
                }
                "openAppSettings" -> {
                    // For phone-specific switches such as ColorOS's
                    // "Allow background activity".
                    startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                        Uri.parse("package:$packageName")))
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        receive(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        receive(intent)
    }

    private fun receive(intent: Intent?) {
        if (intent?.action != Intent.ACTION_SEND || intent.type != "text/plain") return
        pendingShare = intent.getStringExtra(Intent.EXTRA_TEXT) ?: return
        // Nudge Dart if it's already running; it then calls takeSharedText.
        channel?.invokeMethod("shared", null)
    }
}
