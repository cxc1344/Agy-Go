package dev.agygo.runtime

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.Service
import android.content.Intent
import android.os.Build
import android.os.IBinder

/**
 * Keeps the PRoot Ubuntu + agy CLI + agy-go-bridge processes alive while backgrounded.
 */
class AgyForegroundService : Service() {
    companion object {
        private const val CHANNEL_ID = "agy_go_runtime"
        private const val NOTIF_ID = 4080
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        ensureChannel()
        val notif = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
                .setContentTitle("Agy-Go 本机引擎运行中")
                .setContentText("PRoot Ubuntu · agy --remote-control · 127.0.0.1:4080")
                .setSmallIcon(android.R.drawable.stat_notify_sync)
                .setOngoing(true)
                .build()
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
                .setContentTitle("Agy-Go 本机引擎运行中")
                .setSmallIcon(android.R.drawable.stat_notify_sync)
                .build()
        }
        startForeground(NOTIF_ID, notif)
        return START_STICKY
    }

    override fun onBind(intent: Intent?): IBinder? = null

    private fun ensureChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val mgr = getSystemService(NotificationManager::class.java)
            mgr.createNotificationChannel(
                NotificationChannel(CHANNEL_ID, "Agy-Go Runtime", NotificationManager.IMPORTANCE_LOW)
            )
        }
    }
}
