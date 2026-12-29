package io.github.otantalum.toloka_client

import org.libtorrent4j.AddTorrentParams
import org.libtorrent4j.SessionManager
import org.libtorrent4j.SessionParams
import org.libtorrent4j.SettingsPack
import org.libtorrent4j.TorrentInfo
import org.libtorrent4j.swig.libtorrent
import org.libtorrent4j.swig.settings_pack.bool_types
import org.libtorrent4j.swig.settings_pack.int_types
import java.io.File
import java.util.concurrent.atomic.AtomicInteger

class StreamException(val code: String, val details: Any? = null) : Exception(code)

/** [busy] — ще є що качати; [complete] — увесь файл на диску; [fraction] — від 0 до 1. */
class DownloadProgress(
    val busy: Boolean = false,
    val complete: Boolean = false,
    val chunked: Boolean = false,
    val fraction: Double = 0.0,
    val downloadRate: Int = 0,
    val error: String? = null,
)

/**
 * Відкриває торент і віддає вибраний файл плеєру під час завантаження.
 * Публічні методи викликаються з одного потоку, крім [supersede].
 */
class TorrentStreamer(
    private val directory: File,
    cache: File,
    private val spareBytes: Long = 300L * 1024 * 1024,
    /** Більший файл не зберігається цілком: на диску лише частина навколо місця перегляду. */
    private val maxBytes: Long = Long.MAX_VALUE,
    private val createFile: (File) -> Unit = {},
    /**
     * Відкривати файл заново для кожного блоку, а не тримати його відображеним у пам'ять.
     * На Windows не годиться: антивірус перевіряє файл після кожного закриття,
     * і завантаження падає до 2 МБ/с.
     */
    private val reopenFile: Boolean = true,
    /** Питати https-трекери через [TrackerRelay], бо libtorrent на Android цього не вміє. */
    private val relayTrackers: Boolean = false,
) {
    private val cache = VideoCache(cache)
    private var session: SessionManager? = null
    private var params: AddTorrentParams? = null
    private var relay: TrackerRelay? = null
    private var store: PieceStore? = null
    private var server: StreamServer? = null
    private val checkpoint = File(directory, "checkpoint")

    /** Чи було що качати під час останньої перевірки. Можна читати з будь-якого потоку. */
    @Volatile var busy = false
        private set

    private val latest = AtomicInteger()
    private val searchLock = Any()

    /** Потік, який зараз чекає на метадані magnet. */
    private var searching: Thread? = null

    /**
     * Відкритий торент більше не потрібен. Викликається з будь-якого потоку, щойно
     * надійшов новий «open» чи «close»: інакше вони чекали б, доки закінчиться пошук
     * учасників мертвої роздачі. Повертає номер для наступного [open].
     */
    fun supersede(): Int = synchronized(searchLock) {
        searching?.interrupt()
        latest.incrementAndGet()
    }

    /** [ticket] — результат [supersede]; застарілий «open» одразу завершується. */
    fun open(torrent: ByteArray?, magnet: String?, ticket: Int): List<Map<String, Any>> {
        close()
        if (ticket != latest.get()) throw StreamException("cancelled")
        busy = true
        directory.mkdirs()
        val settings = SettingsPack.defaultSettings().apply {
            // Коли вибрані частини докачано, libtorrent вважає торент готовим і відключає всіх
            // роздавачів на хвилину. А ми вибираємо частини порціями, і решта ще попереду.
            setBoolean(bool_types.close_redundant_connections.swigValue(), false)
            // Після перемотування спершу доходить усе, що вже замовлено: типово це 3 с.
            setInteger(int_types.request_queue_time.swigValue(), 1)
            // PieceStore чекає на сповіщення про кожен блок, а зайві libtorrent відкидає.
            setInteger(int_types.alert_queue_size.swigValue(), 20_000)
            // Учасник без uTP забирав би 3 с на марну спробу. Згодом PieceStore вмикає і uTP.
            // Для magnet метадані важливіші, тож там одразу пробуємо все.
            setBoolean(bool_types.enable_outgoing_utp.swigValue(), torrent == null)
        }
        val sessionParams = SessionParams(settings).apply {
            // Записаний блок одразу видно у файлі, без буфера запису libtorrent.
            if (reopenFile) setPosixDiskIO()
        }
        val session = SessionManager().also { session = it }
        session.start(sessionParams)
        val relay = TrackerRelay().also { relay = it }

        // TorrentInfo не зберігає трекерів і вебджерел, тому тримаємо повні параметри.
        val params = if (torrent != null) {
            val file = File(directory, "source.torrent").apply { writeBytes(torrent) }
            AddTorrentParams(libtorrent.load_torrent_file(file.path)).apply {
                if (relayTrackers) trackers = trackers.map(relay::wrap)
                urlSeeds = urlSeeds.map(relay::wrapSeed)
            }
        } else {
            val link = if (relayTrackers) relay.wrapMagnet(magnet!!) else magnet!!
            val metadata = fetchMetadata(session, link, ticket)
            AddTorrentParams.parseMagnetUri(link).apply { torrentInfo = TorrentInfo(metadata) }
        }
        this.params = params
        if (!params.torrentInfo.isPrivate) {
            // Інакше наступний трекер питають лише тоді, коли попередній не відповів за 10 с.
            session.applySettings(SettingsPack().setBoolean(bool_types.announce_to_all_tiers.swigValue(), true))
        }
        return filesWith(VIDEO_EXTENSIONS).ifEmpty { throw StreamException("no_video") }
    }

    private fun fetchMetadata(session: SessionManager, magnet: String, ticket: Int): ByteArray {
        synchronized(searchLock) {
            if (ticket != latest.get()) throw StreamException("cancelled")
            searching = Thread.currentThread()
        }
        // Після переривання fetchMagnet сам прибирає за собою й повертає null.
        val metadata = try {
            session.fetchMagnet(magnet, METADATA_TIMEOUT_SECONDS, directory)
        } finally {
            synchronized(searchLock) {
                searching = null
                // Переривання могло запізнитися й дісталося б наступній команді.
                Thread.interrupted()
            }
        }
        if (ticket != latest.get()) throw StreamException("cancelled")
        return metadata ?: throw StreamException("no_metadata")
    }

    /** Текстові субтитри, що лежать у торенті окремими файлами. */
    fun subtitles(): List<Map<String, Any>> =
        filesWith(SUBTITLE_EXTENSIONS).filter { it["size"] as Long <= MAX_SUBTITLE_BYTES }

    private fun filesWith(extensions: Set<String>): List<Map<String, Any>> {
        val files = (params ?: throw StreamException("closed")).torrentInfo.files()
        return (0 until files.numFiles())
            .filter { files.fileName(it).substringAfterLast('.').lowercase() in extensions }
            .map {
                mapOf(
                    "index" to it,
                    "name" to files.fileName(it),
                    "path" to files.filePath(it).replace(File.separatorChar, '/'),
                    "size" to files.fileSize(it),
                )
            }
    }

    /** Разом із відео качаються й файли [subtitles]. [limit] замінює [maxBytes]. */
    fun stream(fileIndex: Int, subtitles: List<Int>, limit: Long? = null): String {
        val session = session ?: throw StreamException("closed")
        val params = params ?: throw StreamException("closed")
        check(store == null) { "Only one file can be streamed per open()" }
        val store = PieceStore(session, params, fileIndex, directory, cache, subtitles, spareBytes, limit ?: maxBytes, createFile).also { store = it }
        return StreamServer(store).also { server = it }.url
    }

    /** null — файл ще качається. */
    fun subtitle(index: Int): ByteArray? = (store ?: throw StreamException("closed")).sideFile(index)

    fun stats(): Map<String, Any?> {
        val store = store ?: throw StreamException("closed")
        busy = store.busy()
        return store.stats()
    }

    /** null — файл ще не вибрано. */
    fun progress(): DownloadProgress? {
        if (store == null) return null
        val stats = stats()
        return DownloadProgress(
            busy = busy,
            complete = stats["progress"] == 1.0,
            chunked = stats["chunked"] as Boolean,
            fraction = stats["progress"] as Double,
            downloadRate = stats["downloadRate"] as Int,
            error = stats["error"] as String?,
        )
    }

    /** Зупиняє обмін, лишаючи файл доступним плеєру. */
    fun pause() {
        session?.pause()
    }

    fun resume() {
        session?.resume()
    }

    /** Запам'ятовує докачане на випадок, якщо система завершить застосунок у фоні. */
    fun saveCheckpoint() {
        store?.checkpoint(checkpoint)
    }

    /** Після такого завершення переносить докачане в кеш і прибирає решту. */
    fun recover() {
        cache.recover(checkpoint)
        close()
    }

    fun close() {
        server?.close()
        server = null
        val finished = store?.apply { close() }
        store = null
        params = null
        busy = false
        session?.stop()
        session = null
        // Останнім libtorrent повідомляє трекеру, що роздачу закрито.
        relay?.close()
        relay = null
        finished?.keep()
        directory.deleteRecursively()
    }

    /** Видаляє останнє відео. Відкрите закриває, бо інакше воно потрапило б у кеш згодом. */
    fun clearCache() {
        close()
        cache.clear()
    }

    private companion object {
        const val METADATA_TIMEOUT_SECONDS = 45
        val VIDEO_EXTENSIONS =
            setOf("mkv", "mp4", "avi", "m4v", "mov", "ts", "m2ts", "webm", "wmv", "mpg", "mpeg", "vob")
        val SUBTITLE_EXTENSIONS = setOf("srt", "ass", "ssa", "vtt")
        const val MAX_SUBTITLE_BYTES = 10L * 1024 * 1024
    }
}
