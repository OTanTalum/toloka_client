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

class StreamException(val code: String, val details: Any? = null) : Exception(code)

/**
 * Відкриває торент і віддає вибраний файл плеєру під час завантаження.
 * Публічні методи викликаються з одного потоку.
 */
class TorrentStreamer(private val directory: File, cache: File) {
    private val cache = VideoCache(cache)
    private var session: SessionManager? = null
    private var params: AddTorrentParams? = null
    private var store: PieceStore? = null
    private var server: StreamServer? = null

    fun open(torrent: ByteArray?, magnet: String?): List<Map<String, Any>> {
        close()
        directory.mkdirs()
        val settings = SettingsPack.defaultSettings().apply {
            // Коли вибрані частини докачано, libtorrent вважає торент готовим і відключає всіх
            // роздавачів на хвилину. А ми вибираємо частини порціями, і решта ще попереду.
            setBoolean(bool_types.close_redundant_connections.swigValue(), false)
            // Після перемотування спершу доходить усе, що вже замовлено: типово це 3 с.
            setInteger(int_types.request_queue_time.swigValue(), 1)
            // Учасник без uTP забирав би 3 с на марну спробу. Згодом PieceStore вмикає і uTP.
            // Для magnet метадані важливіші, тож там одразу пробуємо все.
            setBoolean(bool_types.enable_outgoing_utp.swigValue(), torrent == null)
        }
        val sessionParams = SessionParams(settings).apply {
            // Перевірену частину одразу видно у файлі, без буфера запису libtorrent.
            setPosixDiskIO()
        }
        val session = SessionManager().also { session = it }
        session.start(sessionParams)

        // TorrentInfo не зберігає трекерів і вебджерел, тому тримаємо повні параметри.
        val params = if (torrent != null) {
            val file = File(directory, "source.torrent").apply { writeBytes(torrent) }
            AddTorrentParams(libtorrent.load_torrent_file(file.path))
        } else {
            val metadata = session.fetchMagnet(magnet, METADATA_TIMEOUT_SECONDS, directory)
                ?: throw StreamException("no_metadata")
            AddTorrentParams.parseMagnetUri(magnet).apply { torrentInfo = TorrentInfo(metadata) }
        }
        this.params = params
        if (!params.torrentInfo.isPrivate) {
            // Інакше наступний трекер питають лише тоді, коли попередній не відповів за 10 с.
            session.applySettings(SettingsPack().setBoolean(bool_types.announce_to_all_tiers.swigValue(), true))
        }
        val files = params.torrentInfo.files()
        val videos = (0 until files.numFiles())
            .filter { files.fileName(it).substringAfterLast('.').lowercase() in VIDEO_EXTENSIONS }
            .map {
                mapOf(
                    "index" to it,
                    "name" to files.fileName(it),
                    "path" to files.filePath(it),
                    "size" to files.fileSize(it),
                )
            }
        if (videos.isEmpty()) throw StreamException("no_video")
        return videos
    }

    fun stream(fileIndex: Int): String {
        val session = session ?: throw StreamException("closed")
        val params = params ?: throw StreamException("closed")
        check(store == null) { "Only one file can be streamed per open()" }
        val store = PieceStore(session, params, fileIndex, directory, cache).also { store = it }
        return StreamServer(store).also { server = it }.url
    }

    fun stats(): Map<String, Any?> = store?.stats() ?: throw StreamException("closed")

    fun close() {
        server?.close()
        server = null
        val finished = store?.apply { close() }
        store = null
        params = null
        session?.stop()
        session = null
        finished?.keep()
        directory.deleteRecursively()
    }

    private companion object {
        const val METADATA_TIMEOUT_SECONDS = 45
        val VIDEO_EXTENSIONS =
            setOf("mkv", "mp4", "avi", "m4v", "mov", "ts", "m2ts", "webm", "wmv", "mpg", "mpeg", "vob")
    }
}
