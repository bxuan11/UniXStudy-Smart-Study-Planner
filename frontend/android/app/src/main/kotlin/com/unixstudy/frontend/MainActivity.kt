package com.unixstudy.frontend

import io.flutter.embedding.android.FlutterActivity

class MainActivity : FlutterActivity() {

    // UX_EXAM_LAUNCH_ONCE_V1
    // State is owned by Android, not by a Dart isolate that hot restart resets.
    private var examLaunchPayload: String? = null

    override fun onCreate(savedInstanceState: android.os.Bundle?) {
        val launch = intent
        val fromHistory = launch != null &&
            (launch.flags and android.content.Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY) != 0
        if (savedInstanceState == null && !fromHistory &&
            launch?.action == "SELECT_NOTIFICATION") {
            examLaunchPayload = launch.getStringExtra("payload")
        }
        super.onCreate(savedInstanceState)
    }

    override fun onNewIntent(intent: android.content.Intent) {
        // Warm taps are delivered by flutter_local_notifications' existing callback.
        // They must never be replayed as a cold launch on hot restart.
        examLaunchPayload = null
        super.onNewIntent(intent)
    }

    override fun configureFlutterEngine(flutterEngine: io.flutter.embedding.engine.FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        io.flutter.plugin.common.MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "unixstudy/notification_launch_once"
        ).setMethodCallHandler { call, result ->
            if (call.method == "consumeLaunchPayload") {
                val payload = examLaunchPayload
                examLaunchPayload = null
                result.success(payload)
            } else {
                result.notImplemented()
            }
        }
    }
}

