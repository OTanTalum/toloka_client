package io.github.otantalum.toloka_client

import android.content.pm.PackageManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    private val worker = Executors.newSingleThreadExecutor()
    private val streamer by lazy { TorrentStreamer(File(noBackupFilesDir, "torrents"), File(cacheDir, "last-video")) }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Прибирає залишки, якщо систему змусили закрити застосунок під час перегляду.
        worker.execute { streamer.close() }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "toloka_client/device")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "isTv" -> result.success(packageManager.hasSystemFeature(PackageManager.FEATURE_LEANBACK))
                    else -> result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "toloka_client/torrent")
            .setMethodCallHandler { call, result ->
                worker.execute {
                    val outcome = runCatching<Any?> {
                        when (call.method) {
                            "open" -> streamer.open(call.argument("torrent"), call.argument("magnet"))
                            "stream" -> streamer.stream(call.argument<Int>("index")!!, call.argument<List<Int>>("subtitles")!!)
                            "subtitles" -> streamer.subtitles()
                            "subtitle" -> streamer.subtitle(call.argument<Int>("index")!!)
                            "stats" -> streamer.stats()
                            "close" -> { streamer.close(); null }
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

    override fun onDestroy() {
        worker.execute { streamer.close() }
        worker.shutdown()
        super.onDestroy()
    }
}
