package com.example.wake_up_app

import android.app.KeyguardManager
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {

    // True only while an alarm is ringing (or its good-morning screen shows).
    private var alarmMode = false

    private fun keyguardLocked(): Boolean {
        val km = getSystemService(Context.KEYGUARD_SERVICE) as KeyguardManager
        return km.isKeyguardLocked
    }

    // Show above the lock screen and turn the screen on. Used only while an alarm rings.
    @Suppress("DEPRECATION")
    private fun overLock(on: Boolean) {
        alarmMode = on
        if (Build.VERSION.SDK_INT >= 27) {
            setShowWhenLocked(on)
            setTurnScreenOn(on)
        } else if (on) {
            window.addFlags(
                WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or
                    WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON
            )
        } else {
            window.clearFlags(
                WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or
                    WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON
            )
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Opened while the phone is locked = started by an alarm.
        if (keyguardLocked()) overLock(true)
    }

    override fun onStop() {
        super.onStop()
        // Normal use: never stay above the lock screen.
        if (!alarmMode) overLock(false)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        if (keyguardLocked()) overLock(true)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "daylight/lock")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "overLock" -> {
                        overLock((call.arguments as? Boolean) ?: false)
                        result.success(null)
                    }
                    "isLocked" -> result.success(keyguardLocked())
                    else -> result.notImplemented()
                }
            }
    }
}