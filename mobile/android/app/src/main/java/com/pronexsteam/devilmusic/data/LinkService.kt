package com.pronexsteam.devilmusic.data

import android.annotation.SuppressLint
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import android.os.PowerManager
import android.util.Log
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.app.ServiceCompat
import androidx.core.content.ContextCompat
import com.pronexsteam.devilmusic.DevilApp
import com.pronexsteam.devilmusic.MainActivity
import com.pronexsteam.devilmusic.R
import com.pronexsteam.devilmusic.t
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/** Keeps downloads by link going while the app is not on the screen, with their progress in the shade. */
class LinkService : Service() {
    private var watch: Job? = null
    private var awake: PowerManager.WakeLock? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == STOP) LinkDownloads.jobs.filter { it.isActive }.forEach { LinkDownloads.cancel(it.id) }
        try {
            ServiceCompat.startForeground(this, NOTE, progress(), if (Build.VERSION.SDK_INT >= 29) ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC else 0)
        } catch (error: Exception) {
            Log.w(DevilApp.TAG, "the service of the downloads", error)
            stopSelf()
            return START_NOT_STICKY
        }
        if (watch?.isActive != true) {
            awake = getSystemService(PowerManager::class.java)?.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "DevilMusic:links")
                ?.apply { setReferenceCounted(false); acquire(LONGEST) }
            watch = DevilApp.scope.launch {
                while (LinkDownloads.busy) {
                    delay(800)
                    if (LinkDownloads.busy) show(this@LinkService, NOTE, progress())
                }
                ServiceCompat.stopForeground(this@LinkService, ServiceCompat.STOP_FOREGROUND_REMOVE)
                stopSelf()
            }
        }
        return START_NOT_STICKY
    }

    /** Android lets such work run for six hours a day. */
    override fun onTimeout(startId: Int, fgsType: Int) { stopSelf() }

    override fun onDestroy() {
        watch?.cancel()
        awake?.takeIf { it.isHeld }?.release()
        super.onDestroy()
    }

    private fun progress(): Notification {
        val job = LinkDownloads.jobs.firstOrNull { it.state == LinkState.RUNNING }
        val more = LinkDownloads.jobs.count { it.isActive } - 1
        val percent = ((job?.part ?: 0f) * 100).toInt()
        val stop = PendingIntent.getService(this, 2, Intent(this, LinkService::class.java).setAction(STOP), PendingIntent.FLAG_IMMUTABLE)
        return builder(this)
            .setContentTitle(job?.title?.ifEmpty { null } ?: t("Downloads"))
            .setContentText((job?.step ?: "$percent%") + if (more > 0) " \u00B7 +$more" else "")
            .setProgress(100, percent, job == null || job.step != null || job.total == 0L)
            .setOngoing(true).setOnlyAlertOnce(true).setCategory(NotificationCompat.CATEGORY_PROGRESS)
            .setForegroundServiceBehavior(NotificationCompat.FOREGROUND_SERVICE_IMMEDIATE)
            .addAction(0, t("Cancel"), stop)
            .build()
    }

    companion object {
        private const val STOP = "stop"
        private const val CHANNEL = "links"
        private const val NOTE = 71
        private const val LONGEST = 3 * 60 * 60 * 1000L

        /** Refused only when the app is not on the screen; the download then goes on for as long as Android lets it. */
        fun start(context: Context) {
            runCatching { ContextCompat.startForegroundService(context, Intent(context, LinkService::class.java)) }
                .onFailure { Log.w(DevilApp.TAG, "the service of the downloads", it) }
        }

        fun finished(context: Context, job: LinkJob) {
            if (MainActivity.onScreen) return
            val note = builder(context).setContentTitle(t("Download finished")).setContentText(job.title.ifEmpty { job.name }).setAutoCancel(true).build()
            show(context, job.id.hashCode(), note)
        }

        private fun builder(context: Context): NotificationCompat.Builder {
            NotificationManagerCompat.from(context).createNotificationChannel(NotificationChannel(CHANNEL, t("Downloads"), NotificationManager.IMPORTANCE_LOW))
            val open = Intent(context, MainActivity::class.java).putExtra(MainActivity.OPEN_LINKS, true).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP)
            return NotificationCompat.Builder(context, CHANNEL).setSmallIcon(R.drawable.ic_note)
                .setContentIntent(PendingIntent.getActivity(context, 3, open, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT))
        }

        /** Without the listener's yes to notifications nothing is shown, and nothing else changes. */
        @SuppressLint("MissingPermission")
        private fun show(context: Context, id: Int, note: Notification) {
            runCatching { NotificationManagerCompat.from(context).takeIf { it.areNotificationsEnabled() }?.notify(id, note) }
        }
    }
}
