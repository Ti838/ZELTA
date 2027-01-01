package org.zelta.zelta_app

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.net.wifi.WifiManager
import android.os.Build
import android.os.IBinder
import android.os.PowerManager

/** Keeps monitoring alive with screen off using connectedDevice FGS + full-screen urgent alarm alerts. */
class GuardForegroundService : Service() {
    private lateinit var notifications: NotificationManager
    private var wake: PowerManager.WakeLock? = null
    private var wifi: WifiManager.WifiLock? = null
    private var multicast: WifiManager.MulticastLock? = null
    private var lastLevel: String = "IDLE"
    private var lastTitle: String = "Watching"
    private var lastText: String = "Connecting to server"

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        alarmPlayer = AlarmPlayer(this)
        notifications = getSystemService(NotificationManager::class.java)
        notifications.createNotificationChannel(
            NotificationChannel(CH_QUIET, "Zelta Watching", NotificationManager.IMPORTANCE_LOW).apply {
                description = "Persistent status while Zelta is monitoring"
            }
        )
        notifications.createNotificationChannel(
            NotificationChannel(CH_URGENT, "Zelta Emergency Alerts", NotificationManager.IMPORTANCE_HIGH).apply {
                description = "High-priority danger and connection-loss alerts that can wake the lock screen"
                setSound(null, null) // AlarmPlayer drives USAGE_ALARM audio directly
                lockscreenVisibility = Notification.VISIBILITY_PUBLIC
            }
        )
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_STOP -> {
                alarmPlayer?.stop()
                onStopRequested?.invoke()
                stopSelf()
                return START_NOT_STICKY
            }
            ACTION_SILENCE -> {
                alarmPlayer?.stop()
                onSilenceRequested?.invoke()
                return START_STICKY
            }
            ACTION_UPDATE -> {
                val level = intent.getStringExtra(EXTRA_LEVEL) ?: lastLevel
                val soundLevel = intent.getStringExtra(EXTRA_SOUND_LEVEL) ?: "IDLE"
                val title = intent.getStringExtra(EXTRA_TITLE) ?: lastTitle
                val text = intent.getStringExtra(EXTRA_TEXT) ?: lastText
                val soundEnabled = intent.getBooleanExtra(EXTRA_SOUND_ENABLED, true)
                val vibrationEnabled = intent.getBooleanExtra(EXTRA_VIBRATION_ENABLED, true)
                val urgent = level == "DANGER" || level == "FAULT"
                val fullScreen = level == "DANGER"
                ensureForeground(title, text)
                alarmPlayer?.play(soundLevel, soundEnabled, vibrationEnabled)
                if (level != lastLevel || title != lastTitle || text != lastText) {
                    notifications.notify(ID_QUIET, buildNotification(CH_QUIET, title, text, fullScreen = false))
                    if (urgent && level != lastLevel) {
                        notifications.notify(ID_URGENT, buildNotification(CH_URGENT, title, text, fullScreen = fullScreen))
                    } else if (!urgent) {
                        notifications.cancel(ID_URGENT)
                    }
                    lastLevel = level
                    lastTitle = title
                    lastText = text
                }
                return START_STICKY
            }
            else -> {
                ensureForeground("Zelta is watching", "Looking for server on local Wi-Fi")
                acquireLocks()
                running = true
                return START_STICKY
            }
        }
    }

    private fun ensureForeground(title: String, text: String) {
        val notif = buildNotification(CH_QUIET, title, text, fullScreen = false)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(ID_QUIET, notif, ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE)
        } else {
            startForeground(ID_QUIET, notif)
        }
    }

    private fun acquireLocks() {
        if (wake?.isHeld != true) {
            wake = getSystemService(PowerManager::class.java)
                .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "zelta:guard")
                .apply { @Suppress("WakelockTimeout") acquire() }
        }
        val wm = applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
        if (wifi?.isHeld != true) {
            @Suppress("DEPRECATION")
            val mode = if (Build.VERSION.SDK_INT >= 29) {
                WifiManager.WIFI_MODE_FULL_LOW_LATENCY
            } else {
                WifiManager.WIFI_MODE_FULL_HIGH_PERF
            }
            wifi = wm.createWifiLock(mode, "zelta:wifi").apply { acquire() }
        }
        if (multicast?.isHeld != true) {
            multicast = wm.createMulticastLock("zelta:mcast").apply {
                setReferenceCounted(false)
                acquire()
            }
        }
    }

    private fun buildNotification(
        channel: String,
        title: String,
        text: String,
        fullScreen: Boolean,
    ): Notification {
        val openIntent = Intent(this, MainActivity::class.java).apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        }
        val open = PendingIntent.getActivity(
            this,
            if (fullScreen) 10 else 0,
            openIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val silence = PendingIntent.getService(
            this, 1,
            Intent(this, GuardForegroundService::class.java).setAction(ACTION_SILENCE),
            PendingIntent.FLAG_IMMUTABLE
        )
        val stop = PendingIntent.getService(
            this, 2,
            Intent(this, GuardForegroundService::class.java).setAction(ACTION_STOP),
            PendingIntent.FLAG_IMMUTABLE
        )
        val builder = Notification.Builder(this, channel)
            .setSmallIcon(R.drawable.ic_drop)
            .setContentTitle(title)
            .setContentText(text)
            .setContentIntent(open)
            .setOnlyAlertOnce(channel == CH_QUIET)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .setCategory(if (channel == CH_URGENT) Notification.CATEGORY_ALARM else Notification.CATEGORY_SERVICE)
            .setOngoing(channel == CH_QUIET || fullScreen)
            .addAction(Notification.Action.Builder(null, "Silence", silence).build())
            .addAction(Notification.Action.Builder(null, "Stop", stop).build())

        if (fullScreen) {
            val canFsi = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
                notifications.canUseFullScreenIntent()
            } else {
                true
            }
            if (canFsi) {
                builder.setFullScreenIntent(open, true)
            }
        }
        return builder.build()
    }

    override fun onDestroy() {
        running = false
        alarmPlayer?.stop()
        alarmPlayer = null
        notifications.cancel(ID_URGENT)
        wifi?.let { if (it.isHeld) runCatching { it.release() } }
        multicast?.let { if (it.isHeld) runCatching { it.release() } }
        wake?.let { if (it.isHeld) runCatching { it.release() } }
        super.onDestroy()
    }

    companion object {
        const val CH_QUIET = "zelta_watching"
        const val CH_URGENT = "zelta_urgent"
        const val ID_QUIET = 1
        const val ID_URGENT = 2
        const val ACTION_START = "org.zelta.guard.START"
        const val ACTION_UPDATE = "org.zelta.guard.UPDATE"
        const val ACTION_STOP = "org.zelta.guard.STOP"
        const val ACTION_SILENCE = "org.zelta.guard.SILENCE"
        const val EXTRA_LEVEL = "level"
        const val EXTRA_SOUND_LEVEL = "sound_level"
        const val EXTRA_TITLE = "title"
        const val EXTRA_TEXT = "text"
        const val EXTRA_SOUND_ENABLED = "sound_enabled"
        const val EXTRA_VIBRATION_ENABLED = "vibration_enabled"

        @Volatile var running = false
        @Volatile var alarmPlayer: AlarmPlayer? = null
        @Volatile var onSilenceRequested: (() -> Unit)? = null
        @Volatile var onStopRequested: (() -> Unit)? = null
    }
}

