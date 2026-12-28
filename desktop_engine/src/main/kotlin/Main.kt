package io.github.otantalum.toloka_client

import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.io.FileOutputStream
import java.io.PrintStream
import java.nio.file.Files
import java.nio.file.StandardOpenOption
import java.util.Base64
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import kotlin.system.exitProcess

/**
 * Рушій окремим процесом для комп'ютера. Кожен рядок stdin — запит
 * `{"id", "method", "args"}`, кожен рядок stdout — відповідь
 * `{"id", "result"}` або `{"id", "error", "message", "details"}`.
 * Методи ті самі, що й у каналі `toloka_client/torrent` на Android.
 *
 * Кінець stdin означає, що застосунок закрито: завантажене переходить у кеш.
 */
fun main(args: Array<String>) {
    val out = PrintStream(System.out, false, "UTF-8")
    // У stdout лише відповіді.
    System.setOut(System.err)
    val root = File(args.single()).apply { mkdirs() }
    // Попередній рушій ще може зберігати кеш після закриття застосунку.
    val lock = FileOutputStream(File(root, "lock"))
    lock.channel.lock()

    val streamer = TorrentStreamer(File(root, "torrents"), File(root, "last-video"), SPARE_BYTES, createFile = ::createSparse, reopenFile = !WINDOWS)
    val worker = Executors.newSingleThreadExecutor()
    worker.execute { streamer.recover() }
    val checkpoints = Executors.newSingleThreadScheduledExecutor()
    // Процес можуть завершити примусово або вимкнути комп'ютер.
    checkpoints.scheduleWithFixedDelay(
        { worker.execute { runCatching { streamer.saveCheckpoint() } } }, 10, 10, TimeUnit.SECONDS,
    )

    System.`in`.bufferedReader(Charsets.UTF_8).forEachLine { line ->
        val request = JSONObject(line)
        val ticket = if (request.getString("method") in SUPERSEDING) streamer.supersede() else 0
        worker.execute {
            val response = JSONObject().put("id", request.getInt("id"))
            try {
                response.put("result", streamer.call(request.getString("method"), request.getJSONObject("args"), ticket))
            } catch (e: Throwable) {
                val known = e as? StreamException
                response.put("error", known?.code ?: "failed")
                    .put("message", e.toString())
                    .put("details", JSONObject.wrap(known?.details))
            }
            out.print("$response\n")
            out.flush()
        }
    }

    checkpoints.shutdownNow()
    streamer.supersede()
    worker.execute { streamer.close() }
    worker.shutdown()
    worker.awaitTermination(15, TimeUnit.SECONDS)
    exitProcess(0)
}

/** Команди, після яких попередній торент уже не потрібен. */
private val SUPERSEDING = setOf("open", "close", "clearCache")

private fun TorrentStreamer.call(method: String, args: JSONObject, ticket: Int): Any = when (method) {
    "open" -> JSONArray(
        open(
            args.optString("torrent").ifEmpty { null }?.let(Base64.getDecoder()::decode),
            args.optString("magnet").ifEmpty { null },
            ticket,
        ),
    )
    "stream" -> stream(
        args.getInt("index"),
        args.getJSONArray("subtitles").map { it as Int },
        if (args.has("limit")) args.getLong("limit") else null,
    )
    "subtitles" -> JSONArray(subtitles())
    "subtitle" -> subtitle(args.getInt("index"))?.let(Base64.getEncoder()::encodeToString) ?: JSONObject.NULL
    "stats" -> JSONObject(stats())
    "close" -> { close(); JSONObject.NULL }
    "clearCache" -> { clearCache(); JSONObject.NULL }
    else -> error("Unknown method $method")
}

/**
 * Перші частини йдуть у кінець файлу. NTFS для звичайного файлу одразу зайняла б
 * місце під увесь фільм і заповнила його нулями, тож запис зупинився б.
 */
private fun createSparse(file: File) {
    Files.newByteChannel(
        file.toPath(),
        StandardOpenOption.CREATE_NEW,
        StandardOpenOption.WRITE,
        StandardOpenOption.SPARSE,
    ).close()
}

/** На Linux інший спосіб запису перехоплює сигнали, без яких Java завершується аварійно. */
private val WINDOWS = System.getProperty("os.name").startsWith("Windows")

/** Система й інші програми теж потребують місця на диску. */
private const val SPARE_BYTES = 2L * 1024 * 1024 * 1024
