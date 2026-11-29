package dev.agygo.runtime

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.Service
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import android.os.PowerManager

/** Foreground lifecycle and vendor-visible status; process ownership stays in the controller. */
class AgyForegroundService : Service() {
    private val controller by lazy { AgyRuntimeController.get(this) }
    private var wakeLock: PowerManager.WakeLock? = null
    private val sink = AgyRuntimeController.Sink { event ->
        if (event["type"] == "status") updateNotification()
    }

    override fun onCreate() {
        super.onCreate()
        controller.addSink(sink)
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        ensureChannel()
        startRuntimeForeground(notification("Agy-Go runtime state changing…"))
        acquireWakeLock()
        when (intent?.action) {
            ACTION_STOP -> {
                controller.stop {
                    stopForeground(STOP_FOREGROUND_REMOVE)
                    stopSelf()
                }
                return START_NOT_STICKY
            }
            ACTION_START -> {
                controller.start { error -> if (error != null) stopSelf() }
                return START_STICKY
            }
            else -> {
                if (controller.shouldRecoverService()) {
                    controller.start { error -> if (error != null) stopSelf() }
                    return START_STICKY
                }
                stopSelf()
                return START_NOT_STICKY
            }
        }
    }

    override fun onTaskRemoved(rootIntent: Intent?) {
        // Removing the Activity task is deliberately not a runtime stop request.
    }

    override fun onDestroy() {
        controller.removeSink(sink)
        wakeLock?.let { if (it.isHeld) it.release() }
        wakeLock = null
        super.onDestroy()
    }

    override fun onBind(intent: Intent?): IBinder? = null

    private fun updateNotification() {
        val status = controller.status()
        val phase = status["phase"] as? String ?: "unknown"
        val ready = status["engineReady"] == true
        val text = when {
            ready -> "PRoot · official agy · 127.0.0.1:4080"
            else -> status["message"] as? String ?: phase
        }
        val manager = getSystemService(NotificationManager::class.java)
        manager.notify(NOTIFICATION_ID, notification(text))
    }

    private fun notification(text: String): Notification {
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION") Notification.Builder(this)
        }
        return builder
            .setContentTitle("Agy-Go 本机引擎")
            .setContentText(text)
            .setSmallIcon(android.R.drawable.stat_notify_sync)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .build()
    }

    private fun startRuntimeForeground(notification: Notification) {
        if (Build.VERSION.SDK_INT >= 34) {
            startForeground(NOTIFICATION_ID, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE)
        } else {
            startForeground(NOTIFICATION_ID, notification)
        }
    }

    private fun acquireWakeLock() {
        if (wakeLock?.isHeld == true) return
        val power = getSystemService(PowerManager::class.java)
        wakeLock = power.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "agy-go:runtime").apply {
            setReferenceCounted(false)
            acquire()
        }
    }

    private fun ensureChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            getSystemService(NotificationManager::class.java).createNotificationChannel(
                NotificationChannel(CHANNEL_ID, "Agy-Go Runtime", NotificationManager.IMPORTANCE_LOW)
            )
        }
    }

    companion object {
        const val ACTION_START = "dev.agygo.runtime.START"
        const val ACTION_STOP = "dev.agygo.runtime.STOP"
        private const val CHANNEL_ID = "agy_go_runtime"
        private const val NOTIFICATION_ID = 4080
    }
}
