package app.lingora.lingora_ai

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Binder
import android.os.Build
import androidx.core.app.NotificationCompat
import androidx.core.app.ServiceCompat

class ModelDownloadService : Service() {
    inner class DownloadBinder : Binder() {
        fun start(onTimeout: () -> Unit) {
            val channelId = "model_downloads"
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                getSystemService(NotificationManager::class.java).createNotificationChannel(
                    NotificationChannel(
                        channelId,
                        getString(R.string.model_download_channel),
                        NotificationManager.IMPORTANCE_LOW,
                    ),
                )
            }
            val openApp = PendingIntent.getActivity(
                this@ModelDownloadService,
                0,
                Intent(this@ModelDownloadService, MainActivity::class.java)
                    .addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP),
                PendingIntent.FLAG_IMMUTABLE,
            )
            val notification = NotificationCompat.Builder(this@ModelDownloadService, channelId)
                .setSmallIcon(android.R.drawable.stat_sys_download)
                .setContentTitle("Lingora AI")
                .setContentText(getString(R.string.model_download_running))
                .setContentIntent(openApp)
                .setOngoing(true)
                .setProgress(0, 0, true)
                .build()
            ServiceCompat.startForeground(
                this@ModelDownloadService,
                4701,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC,
            )
            timeoutCallback = onTimeout
        }
    }

    private var timeoutCallback: (() -> Unit)? = null

    override fun onBind(intent: Intent): Binder = DownloadBinder()

    override fun onTimeout(startId: Int, fgsType: Int) {
        ServiceCompat.stopForeground(this, ServiceCompat.STOP_FOREGROUND_REMOVE)
        timeoutCallback?.invoke()
        stopSelf()
    }

    override fun onDestroy() {
        timeoutCallback = null
        ServiceCompat.stopForeground(this, ServiceCompat.STOP_FOREGROUND_REMOVE)
        super.onDestroy()
    }
}
