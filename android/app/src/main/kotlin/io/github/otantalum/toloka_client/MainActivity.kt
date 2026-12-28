package io.github.otantalum.toloka_client

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.provider.Settings
import android.util.Log
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.android.RenderMode
import io.flutter.embedding.android.TransparencyMode
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    private val worker = Executors.newSingleThreadExecutor()
    private val streamer by lazy {
        TorrentStreamer(File(noBackupFilesDir, "torrents"), File(cacheDir, "last-video"), maxBytes = MAX_VIDEO_BYTES)
    }
    private val isTv by lazy { packageManager.hasSystemFeature(PackageManager.FEATURE_LEANBACK) }

    private var links: MethodChannel? = null

    /** Фільм, відкритий у плеєрі. */
    private var film: OpenFilm? = null
    private var visible = false

    private inner class OpenFilm(override val title: String) : DownloadService.Film {
        override var meteredAllowed = false

        override fun check(run: Boolean, reply: (DownloadProgress?) -> Unit) = worker.execute {
            val progress = runCatching {
                if (run) streamer.resume() else streamer.pause()
                streamer.saveCheckpoint()
                streamer.progress()
            }.getOrElse { DownloadProgress(error = "failed") }
            runOnUiThread { reply(progress) }
        }

        override fun pause() = worker.execute { streamer.pause() }
    }

    /** На телевізорі відео лежить під інтерфейсом, див. [TvVideoSurface]. */
    override fun getTransparencyMode() = if (isTv) TransparencyMode.transparent else super.getTransparencyMode()

    override fun getRenderMode() = if (isTv) RenderMode.surface else super.getRenderMode()

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        if (isTv) TvVideoSurface(this, flutterEngine.dartExecutor.binaryMessenger)
        // Прибирає залишки, якщо систему змусили закрити застосунок під час перегляду.
        worker.execute {
            // Без сертифікатів запрацюють лише трекери з http.
            runCatching { trustSystemCertificates(File(noBackupFilesDir, "certificates.pem")) }
                .onFailure { Log.w("MainActivity", "No certificates for trackers", it) }
            streamer.recover()
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "toloka_client/device")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "isTv" -> result.success(isTv)
                    "name" -> result.success(deviceName())
                    "share" -> runCatching { share(call.arguments as String) }.fold(
                        { result.success(null) },
                        { result.error("failed", it.toString(), null) },
                    )
                    "install" -> runCatching { installUpdate(File(call.arguments as String)) }.fold(
                        { result.success(null) },
                        { result.error("failed", it.toString(), null) },
                    )
                    else -> result.notImplemented()
                }
            }
        links = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "toloka_client/links").apply {
            setMethodCallHandler { call, result ->
                if (call.method != "initial") return@setMethodCallHandler result.notImplemented()
                result.success(link(intent))
                // Після повороту чи відновлення те саме посилання вже не нове.
                intent.data = null
            }
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "toloka_client/torrent")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "open" -> {
                        val previous = film
                        film = OpenFilm(call.argument<String>("title")!!).also {
                            // Наступна серія успадковує дозвіл попередньої.
                            it.meteredAllowed = previous?.title == it.title && previous.meteredAllowed
                            // Торент міг знайтися вже після згортання.
                            if (!visible) DownloadService.start(this, it)
                        }
                        askForNotifications()
                    }
                    "close" -> {
                        film = null
                        DownloadService.stop(this)
                    }
                }
                val ticket = if (call.method in SUPERSEDING) streamer.supersede() else 0
                worker.execute {
                    val outcome = runCatching<Any?> {
                        when (call.method) {
                            "open" -> streamer.open(call.argument("torrent"), call.argument("magnet"), ticket)
                            "stream" -> streamer.stream(
                                call.argument<Int>("index")!!,
                                call.argument<List<Int>>("subtitles")!!,
                                // Мале число надходить як Int, велике — як Long.
                                call.argument<Number>("limit")?.toLong(),
                            )
                            "subtitles" -> streamer.subtitles()
                            "subtitle" -> streamer.subtitle(call.argument<Int>("index")!!)
                            "stats" -> streamer.stats()
                            "close" -> { streamer.close(); null }
                            "clearCache" -> { streamer.clearCache(); null }
                            else -> error("Unknown method ${call.method}")
                        }
                    }
                    runOnUiThread {
                        outcome.fold(
                            { result.success(it) },
                            {
                                val known = it as? StreamException
                                result.error(known?.code ?: "failed", it.toString(), known?.details)
                            },
                        )
                    }
                }
            }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        link(intent)?.let { links?.invokeMethod("open", it) }
    }

    private fun link(intent: Intent) = intent.dataString?.takeIf { it.startsWith("kinotoloka://") }

    /** Назва, яку людина дала пристрою, або модель. */
    private fun deviceName(): String {
        val given = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N_MR1) {
            Settings.Global.getString(contentResolver, Settings.Global.DEVICE_NAME)
        } else {
            null
        }
        return given?.takeIf { it.isNotBlank() } ?: "${Build.MANUFACTURER} ${Build.MODEL}"
    }

    /** Меню «Надіслати» з Telegram, Viber та іншими. */
    private fun share(text: String) = startActivity(
        Intent.createChooser(
            Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, text),
            null,
        ),
    )

    /** Система сама питає дозвіл на встановлення й перевіряє підпис. */
    private fun installUpdate(apk: File) = startActivity(
        Intent(Intent.ACTION_VIEW)
            .setDataAndType(
                FileProvider.getUriForFile(this, "$packageName.update", apk),
                "application/vnd.android.package-archive",
            )
            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION),
    )

    override fun onStart() {
        super.onStart()
        visible = true
        DownloadService.stop(this)
        worker.execute { streamer.resume() }
    }

    override fun onStop() {
        visible = false
        if (!isFinishing && !isChangingConfigurations) continueInBackground()
        super.onStop()
    }

    private fun continueInBackground() {
        val film = film ?: return
        // Коли все вже докачано, служба лише показала б зайве сповіщення.
        if (streamer.busy) DownloadService.start(this, film) else film.pause()
    }

    /** Без дозволу служба працює, але сповіщення не видно. Питаємо один раз. */
    private fun askForNotifications() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU || isTv || !visible) return
        val permission = Manifest.permission.POST_NOTIFICATIONS
        val preferences = getPreferences(MODE_PRIVATE)
        if (checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED) return
        if (preferences.getBoolean(NOTIFICATIONS_ASKED, false)) return
        preferences.edit().putBoolean(NOTIFICATIONS_ASKED, true).apply()
        requestPermissions(arrayOf(permission), 0)
    }

    override fun onDestroy() {
        film = null
        DownloadService.stop(this)
        streamer.supersede()
        worker.execute { streamer.close() }
        worker.shutdown()
        super.onDestroy()
    }

    private companion object {
        /** Команди, після яких попередній торент уже не потрібен. */
        val SUPERSEDING = setOf("open", "close", "clearCache")
        const val NOTIFICATIONS_ASKED = "notifications_asked"

        /** Доки людина не вибрала іншої межі: на телефонах і телевізорах мало пам'яті, а фільм у 4K буває понад 40 ГБ. */
        const val MAX_VIDEO_BYTES = 2L * 1024 * 1024 * 1024
    }
}
