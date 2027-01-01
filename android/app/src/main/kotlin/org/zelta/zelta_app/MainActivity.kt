package org.zelta.zelta_app

import android.Manifest
import android.app.NotificationManager
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.PowerManager
import android.provider.Settings
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var channel: MethodChannel? = null
    private var localAlarm: AlarmPlayer? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
            setShowWhenLocked(true)
            setTurnScreenOn(true)
        } else {
            @Suppress("DEPRECATION")
            window.addFlags(
                WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or
                    WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON
            )
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        localAlarm = AlarmPlayer(this)
        val mc = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
        channel = mc

        GuardForegroundService.onSilenceRequested = {
            runOnUiThread { mc.invokeMethod("onSilence", null) }
        }
        GuardForegroundService.onStopRequested = {
            runOnUiThread { mc.invokeMethod("onStop", null) }
        }

        mc.setMethodCallHandler { call, result ->
            when (call.method) {
                "startService" -> {
                    if (Build.VERSION.SDK_INT >= 33) {
                        requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 101)
                    }
                    val intent = Intent(this, GuardForegroundService::class.java)
                        .setAction(GuardForegroundService.ACTION_START)
                    startForegroundService(intent)
                    result.success(true)
                }
                "updateStatus" -> {
                    if (GuardForegroundService.running) {
                        val intent = Intent(this, GuardForegroundService::class.java)
                            .setAction(GuardForegroundService.ACTION_UPDATE)
                            .putExtra(GuardForegroundService.EXTRA_LEVEL, call.argument<String>("level"))
                            .putExtra(GuardForegroundService.EXTRA_SOUND_LEVEL, call.argument<String>("soundLevel"))
                            .putExtra(GuardForegroundService.EXTRA_TITLE, call.argument<String>("title"))
                            .putExtra(GuardForegroundService.EXTRA_TEXT, call.argument<String>("text"))
                            .putExtra(GuardForegroundService.EXTRA_SOUND_ENABLED, call.argument<Boolean>("soundEnabled") ?: true)
                            .putExtra(GuardForegroundService.EXTRA_VIBRATION_ENABLED, call.argument<Boolean>("vibrationEnabled") ?: true)
                        startService(intent)
                    }
                    result.success(true)
                }
                "stopService" -> {
                    stopService(Intent(this, GuardForegroundService::class.java))
                    result.success(true)
                }
                "silence" -> {
                    (GuardForegroundService.alarmPlayer ?: localAlarm)?.stop()
                    result.success(true)
                }
                "testAlarm" -> {
                    val level = call.argument<String>("level") ?: "DANGER"
                    val soundEnabled = call.argument<Boolean>("soundEnabled") ?: true
                    val vibrationEnabled = call.argument<Boolean>("vibrationEnabled") ?: true
                    (GuardForegroundService.alarmPlayer ?: localAlarm)?.playTest(level, soundEnabled, vibrationEnabled)
                    result.success(true)
                }
                "isVolumeLow" -> {
                    result.success((GuardForegroundService.alarmPlayer ?: localAlarm)?.isVolumeLow() ?: false)
                }
                "areNotificationsEnabled" -> {
                    val nm = getSystemService(NotificationManager::class.java)
                    result.success(nm.areNotificationsEnabled())
                }
                "openNotificationSettings" -> {
                    val intent = Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).apply {
                        putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
                    }
                    runCatching { startActivity(intent) }
                    result.success(true)
                }
                "canUseFullScreenIntent" -> {
                    val nm = getSystemService(NotificationManager::class.java)
                    val allowed = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
                        nm.canUseFullScreenIntent()
                    } else {
                        true
                    }
                    result.success(allowed)
                }
                "openFullScreenIntentSettings" -> {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
                        val intent = Intent(Settings.ACTION_MANAGE_APP_USE_FULL_SCREEN_INTENT).apply {
                            data = Uri.parse("package:$packageName")
                        }
                        runCatching { startActivity(intent) }
                    }
                    result.success(true)
                }
                "isIgnoringBatteryOptimizations" -> {
                    val pm = getSystemService(PowerManager::class.java)
                    result.success(pm.isIgnoringBatteryOptimizations(packageName))
                }
                "requestIgnoreBatteryOptimizations" -> {
                    val intent = Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS).apply {
                        data = Uri.parse("package:$packageName")
                    }
                    runCatching { startActivity(intent) }
                    result.success(true)
                }
                "openAlarmSettings" -> {
                    runCatching { startActivity(Intent(Settings.ACTION_SOUND_SETTINGS)) }
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun onDestroy() {
        GuardForegroundService.onSilenceRequested = null
        GuardForegroundService.onStopRequested = null
        localAlarm?.stop()
        super.onDestroy()
    }

    companion object {
        private const val CHANNEL = "org.zelta.guard/alarm"
    }
}
