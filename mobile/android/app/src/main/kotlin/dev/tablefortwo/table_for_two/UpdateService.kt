package dev.tablefortwo.table_for_two

import android.app.*
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat
import kotlin.concurrent.thread

class UpdateService : Service() {
    companion object {
        private const val ID = 703
        private const val CHANNEL = "apk_updates"
        const val OPEN = "dev.tablefortwo.OPEN_UPDATE"
        @Volatile var active: UpdateTransfer? = null
            private set
        @Volatile private var state = "idle"
        @Volatile private var last = ""
        @Volatile private var count = 0L

        @Synchronized fun begin(context: Context, transfer: UpdateTransfer) {
            check(active == null)
            last = transfer.digest
            count = 0
            state = "running"
            active = transfer
            try {
                ContextCompat.startForegroundService(context, Intent(context, UpdateService::class.java))
            } catch (e: Exception) {
                active = null
                state = "failed"
                throw e
            }
        }

        @Synchronized fun status(digest: String): Map<String, Any> {
            if (digest != last) return mapOf("state" to "idle")
            val job = active
            return mapOf("state" to state, "bytes" to (job?.bytes?.get() ?: count),
                "verifying" to (job?.verifying ?: false))
        }

        @Synchronized private fun finish(job: UpdateTransfer, result: String) {
            if (active !== job) return
            count = job.bytes.get()
            state = result
            active = null
        }
    }

    private val manager by lazy { getSystemService(NotificationManager::class.java) }
    private val handler = Handler(Looper.getMainLooper())
    private var running: UpdateTransfer? = null
    override fun onBind(intent: Intent?) = null

    private fun notification(job: UpdateTransfer, title: String, ongoing: Boolean): Notification {
        val open = PendingIntent.getActivity(this, ID,
            Intent(this, MainActivity::class.java).setAction(OPEN)
                .addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        val n = NotificationCompat.Builder(this, CHANNEL)
            .setSmallIcon(android.R.drawable.stat_sys_download)
            .setOnlyAlertOnce(true).setContentIntent(open).setAutoCancel(!ongoing)
            .setOngoing(ongoing).setContentTitle(title)
        if (ongoing) {
            val percent = (100 * job.bytes.get() / job.size).toInt().coerceIn(0,100)
            n.setContentText("$percent% · 点按查看更新").setProgress(100, percent, false)
            val pause = PendingIntent.getService(this, ID,
                Intent(this, UpdateService::class.java).setAction("pause"),
                PendingIntent.FLAG_IMMUTABLE)
            n.addAction(android.R.drawable.ic_media_pause, "暂停", pause)
        } else n.setSmallIcon(android.R.drawable.stat_sys_download_done)
            .setContentText("点按返回应用查看更新")
        return n.build()
    }

    private fun update(job: UpdateTransfer) {
        if (running !== job) return
        val title = when {
            job.paused -> "正在暂停"
            job.verifying -> "正在校验更新包"
            else -> "正在下载更新"
        }
        runCatching { manager.notify(ID, notification(job, title, true)) }
        handler.postDelayed({ update(job) }, 1000)
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == "pause") {
            active?.paused = true
            if (running == null && active == null) stopSelf()
            return START_NOT_STICKY
        }
        val job = active ?: return START_NOT_STICKY
        if (running != null) return START_NOT_STICKY
        running = job
        if (Build.VERSION.SDK_INT >= 26) manager.createNotificationChannel(
            NotificationChannel(CHANNEL, "应用更新", NotificationManager.IMPORTANCE_LOW))
        startForeground(ID, notification(job, "正在连接", true))
        update(job)
        thread(name = "apk-download") {
            val lock = getSystemService(PowerManager::class.java)
                .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "$packageName:update")
            val result = try {
                lock.acquire(30 * 60 * 1000L)
                job.run()
                "done"
            } catch (_: Exception) {
                if (job.paused) "paused" else "failed"
            } finally {
                if (lock.isHeld) lock.release()
            }
            handler.post {
                if (running === job) {
                    running = null
                    stopForeground(STOP_FOREGROUND_REMOVE)
                    val title = when (result) {
                        "done" -> "更新包已下载，点按核验并安装"
                        "paused" -> "下载已暂停，可继续下载"
                        else -> "下载中断，点按重试"
                    }
                    runCatching { manager.notify(ID, notification(job, title, false)) }
                    stopSelf()
                }
                finish(job, result)
            }
        }
        return START_NOT_STICKY
    }

    override fun onTimeout(startId: Int, fgsType: Int) {
        running?.paused = true
        stopSelf()
    }

    override fun onDestroy() {
        running?.paused = true
        running = null
        super.onDestroy()
    }
}
