package io.github.otantalum.toloka_client

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.net.ConnectivityManager
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import android.os.SystemClock
import android.util.Log

/**
 * Не дає Android зупинити завантаження, поки застосунок згорнуто.
 *
 * Працює лише у фоні: запускається, коли екран застосунку зникає, і зупиняється,
 * щойно він повертається, фільм закрито або качати більше нічого.
 * Усі методи викликаються з головного потоку.
 */
class DownloadService : Service() {
    /** Відкритий фільм, який треба докачати. */
    interface Film {
        val title: String

        /** Користувач дозволив качати цей фільм у фоні через лімітовану мережу. */
        var meteredAllowed: Boolean

        /** Продовжує або призупиняє обмін і повідомляє стан; null — файл ще не вибрано. */
        fun check(run: Boolean, reply: (DownloadProgress?) -> Unit)

        fun pause()
    }

    private val handler = Handler(Looper.getMainLooper())
    private val notifications by lazy { getSystemService(NotificationManager::class.java) }
    private val connectivity by lazy { getSystemService(ConnectivityManager::class.java) }
    private val wakeLock by lazy {
        getSystemService(PowerManager::class.java)
            .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "toloka_client:download")
            .apply { setReferenceCounted(false) }
    }
    private var started = false
    private var lastBusy = 0L
    private var lastReceived = 0L

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_STOP -> finish(null)
            ACTION_ALLOW_METERED -> {
                film?.meteredAllowed = true
                handler.removeCallbacksAndMessages(null)
                tick()
            }
            else -> begin()
        }
        return START_NOT_STICKY
    }

    private fun begin() {
        // Після startForegroundService це обов'язково, навіть якщо користувач уже повернувся.
        val shown = runCatching {
            val notification = notification("Завантаження триває у фоні", ongoing = true)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                startForeground(NOTIFICATION_ID, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC)
            } else {
                startForeground(NOTIFICATION_ID, notification)
            }
        }.onFailure { Log.w(TAG, "Foreground service refused", it) }.isSuccess
        if (!shown || film == null) return finish(null)
        started = true
        instance = this
        handler.removeCallbacksAndMessages(null)
        lastBusy = SystemClock.elapsedRealtime()
        lastReceived = lastBusy
        wakeLock.acquire(WAKE_LOCK_MILLIS)
        tick()
    }

    private fun tick() {
        val current = film ?: return finish(null)
        val run = current.meteredAllowed || !isMetered()
        current.check(run) { progress ->
            if (!started || film !== current) return@check
            update(run, progress)
            if (started) {
                handler.removeCallbacksAndMessages(null)
                handler.postDelayed(::tick, TICK_MILLIS)
            }
        }
    }

    private fun update(run: Boolean, progress: DownloadProgress?) {
        val now = SystemClock.elapsedRealtime()
        when (progress?.error) {
            null -> {}
            "no_space" -> return finish("Завантаження зупинено: недостатньо місця на пристрої")
            else -> return finish("Завантаження зупинено через помилку")
        }
        if (progress?.busy != true) {
            // Між відкриттям торента й вибором файлу та між відрізками бувають короткі паузи.
            if (now - lastBusy < IDLE_MILLIS) return
            return finish(
                when {
                    progress == null -> null
                    progress.complete -> "Завантажено повністю, можна дивитися"
                    else -> "Завантажено наперед, скільки вміщується на пристрій"
                },
            )
        }
        lastBusy = now
        if (!run) {
            lastReceived = now
            if (wakeLock.isHeld) wakeLock.release()
            show("Пауза: мобільна або лімітована мережа", allowMetered = true)
            return
        }
        if (progress.downloadRate > 0) lastReceived = now
        if (now - lastReceived > STALLED_MILLIS) {
            return finish("Завантаження зупинено: немає з'єднання з учасниками роздачі")
        }
        wakeLock.acquire(WAKE_LOCK_MILLIS)
        val percent = if (progress.chunked) "Завантаження частинами" else "Завантажено ${(progress.fraction * 100).toInt()}%"
        val rate = if (progress.downloadRate == 0) "шукаємо учасників роздачі…"
        else "%.1f МБ/с".format(progress.downloadRate / 1024.0 / 1024)
        show("$percent · $rate")
    }

    private fun isMetered() = connectivity.activeNetwork != null && connectivity.isActiveNetworkMetered

    /** Призупиняє обмін і завершує службу. [message] лишається звичайним сповіщенням. */
    private fun finish(message: String?) {
        started = false
        instance = null
        handler.removeCallbacksAndMessages(null)
        if (wakeLock.isHeld) wakeLock.release()
        film?.pause()
        stopForeground(STOP_FOREGROUND_REMOVE)
        if (message != null && film != null) {
            notifications.notify(RESULT_ID, notification(message, ongoing = false))
        }
        stopSelf()
    }

    /** Android 15+ дає таким службам 6 годин на добу у фоні. */
    override fun onTimeout(startId: Int, fgsType: Int) =
        finish("Android зупинив завантаження у фоні. Відкрийте застосунок, щоб продовжити")

    /** Застосунок змахнули зі списку останніх. */
    override fun onTaskRemoved(rootIntent: Intent?) = finish(null)

    override fun onDestroy() {
        handler.removeCallbacksAndMessages(null)
        if (wakeLock.isHeld) wakeLock.release()
        if (instance === this) instance = null
        super.onDestroy()
    }

    private fun show(text: String, allowMetered: Boolean = false) =
        notifications.notify(NOTIFICATION_ID, notification(text, ongoing = true, allowMetered))

    private fun notification(text: String, ongoing: Boolean, allowMetered: Boolean = false): Notification {
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            notifications.createNotificationChannel(
                NotificationChannel(CHANNEL, "Завантаження у фоні", NotificationManager.IMPORTANCE_LOW),
            )
            Notification.Builder(this, CHANNEL)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this).setPriority(Notification.PRIORITY_LOW)
        }
        // Такий самий намір, як у лаунчера: повертає відкритий фільм, а не запускає застосунок заново.
        val open = Intent(Intent.ACTION_MAIN)
            .addCategory(Intent.CATEGORY_LAUNCHER)
            .setClass(this, MainActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_RESET_TASK_IF_NEEDED)
        builder
            .setSmallIcon(R.drawable.ic_download)
            .setContentTitle(film?.title)
            .setContentText(text)
            .setStyle(Notification.BigTextStyle().bigText(text))
            .setContentIntent(PendingIntent.getActivity(this, 0, open, PendingIntent.FLAG_IMMUTABLE))
            .setOnlyAlertOnce(true)
            .setOngoing(ongoing)
            .setAutoCancel(!ongoing)
        if (allowMetered) builder.addAction(action("Завантажувати", ACTION_ALLOW_METERED))
        if (ongoing) builder.addAction(action("Зупинити", ACTION_STOP))
        return builder.build()
    }

    private fun action(title: String, action: String): Notification.Action {
        val intent = Intent(this, DownloadService::class.java).setAction(action)
        val pending = PendingIntent.getService(this, 0, intent, PendingIntent.FLAG_IMMUTABLE)
        return Notification.Action.Builder(null, title, pending).build()
    }

    companion object {
        private const val TAG = "DownloadService"
        private const val CHANNEL = "download"
        private const val NOTIFICATION_ID = 1
        private const val RESULT_ID = 2
        private const val ACTION_STOP = "stop"
        private const val ACTION_ALLOW_METERED = "allow_metered"
        private const val TICK_MILLIS = 3_000L
        private const val IDLE_MILLIS = 10_000L
        private const val STALLED_MILLIS = 15 * 60_000L

        /** Поновлюється щоразу, тож після збою процесор не лишиться ввімкненим. */
        private const val WAKE_LOCK_MILLIS = 2 * 60_000L

        private var film: Film? = null
        private var instance: DownloadService? = null

        /** Викликати, коли застосунок щойно згорнули: пізніше Android 12+ не дозволить. */
        fun start(context: Context, film: Film) {
            this.film = film
            val intent = Intent(context, DownloadService::class.java)
            try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) context.startForegroundService(intent)
                else context.startService(intent)
            } catch (e: IllegalStateException) {
                // Без служби все як раніше: качається, доки Android не зупинить застосунок.
                Log.w(TAG, "Background download is not allowed", e)
            }
        }

        fun stop(context: Context) {
            film = null
            // Службу, яка ще не встигла запуститися, не можна зупиняти ззовні: вона завершиться сама.
            instance?.finish(null)
            context.getSystemService(NotificationManager::class.java).cancel(RESULT_ID)
        }
    }
}
