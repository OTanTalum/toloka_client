package io.github.otantalum.toloka_client

import com.sun.net.httpserver.HttpServer
import com.sun.net.httpserver.HttpsConfigurator
import com.sun.net.httpserver.HttpsExchange
import com.sun.net.httpserver.HttpsServer
import org.libtorrent4j.AddTorrentParams
import org.libtorrent4j.SessionHandle
import org.libtorrent4j.SessionManager
import org.libtorrent4j.SessionParams
import org.libtorrent4j.SettingsPack
import org.libtorrent4j.ErrorCode
import org.libtorrent4j.TorrentFlags
import org.libtorrent4j.swig.error_code
import org.libtorrent4j.swig.libtorrent
import org.libtorrent4j.swig.settings_pack
import java.io.ByteArrayOutputStream
import java.io.File
import java.net.InetAddress
import java.net.InetSocketAddress
import java.net.ServerSocket
import java.net.Socket
import java.security.MessageDigest
import java.util.Random
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.ConcurrentHashMap.KeySetView
import javax.net.ssl.SSLContext
import kotlin.concurrent.thread

/**
 * Трекер і один роздавач на цьому ж комп'ютері. Роздає файл [size] байтів.
 * Із [tls] адреса трекера в [torrent] починається з https, а роздавач
 * користується http: його libtorrent не довіряє тестовому сертифікату.
 * Із [lagMillis] роздавач дізнається про закрите з'єднання із затримкою, як у справжній мережі.
 */
class Swarm(
    directory: File,
    size: Long,
    tls: SSLContext? = null,
    private val webSeed: String? = null,
    private val lagMillis: Long = 0,
) : AutoCloseable {
    private val ports: KeySetView<Int, Boolean> = ConcurrentHashMap.newKeySet()

    /** Якщо задано, трекер відмовляє всім із цим поясненням. */
    @Volatile var refusal: String? = null

    private val proxy = if (lagMillis > 0) ServerSocket(0, 8, InetAddress.getByName("127.0.0.1")) else null

    private val address = InetSocketAddress(InetAddress.getByName("127.0.0.1"), 0)
    private val tracker = serve(HttpServer.create(address, 0))
    private val secure = tls?.let { serve(HttpsServer.create(address, 0).apply { httpsConfigurator = HttpsConfigurator(it) }) }

    /** Назви клієнтів, які питали трекер через https. */
    val secureAgents: MutableSet<String> = ConcurrentHashMap.newKeySet()

    private fun <T : HttpServer> serve(server: T): T = server.apply {
        createContext("/announce") { exchange ->
            val port = Regex("[?&]port=(\\d+)").find(exchange.requestURI.rawQuery)!!.groupValues[1].toInt()
            // Власну адресу учаснику не повертаємо: він спершу з'єднувався б сам із собою.
            val peers = ports.filter { it != port }.flatMap {
                val open = proxy?.localPort ?: it
                listOf(127, 0, 0, 1, open shr 8, open and 255).map(Int::toByte)
            }.toByteArray()
            ports += port
            if (exchange is HttpsExchange) secureAgents += exchange.requestHeaders.getFirst("User-Agent")
            val body = refusal?.let { "d14:failure reason${it.length}:${it}e".toByteArray() }
                ?: ("d8:intervali60e5:peers${peers.size}:".toByteArray() + peers + "e".toByteArray())
            exchange.sendResponseHeaders(200, body.size.toLong())
            exchange.responseBody.use { it.write(body) }
        }
        start()
    }
    private val session = SessionManager()

    /** Вміст, який роздається. */
    val video = File(directory, "Фільм.mkv")
    val torrent: ByteArray

    init {
        directory.mkdirs()
        video.outputStream().use { out ->
            val random = Random(1)
            val block = ByteArray(1 shl 20)
            var left = size
            while (left > 0) {
                random.nextBytes(block)
                out.write(block, 0, minOf(left, block.size.toLong()).toInt())
                left -= block.size
            }
        }
        val plain = describe("http://127.0.0.1:${tracker.address.port}/announce")
        torrent = secure?.let { describe("https://127.0.0.1:${it.address.port}/announce") } ?: plain
        val settings = SettingsPack.defaultSettings()
            .setString(settings_pack.string_types.listen_interfaces.swigValue(), "127.0.0.1:0")
        // Див. describe.
        session.start(SessionParams(settings).apply { setPosixDiskIO() })
        val file = File(directory, "seed.torrent").apply { writeBytes(plain) }
        val params = AddTorrentParams(libtorrent.load_torrent_file(file.path)).apply { savePath = directory.path }
        val handle = SessionHandle(session.swig()).addTorrent(params, ErrorCode(error_code()))
        handle.setFlags(TorrentFlags.SEED_MODE)
        handle.unsetFlags(TorrentFlags.AUTO_MANAGED)
        handle.resume()
        val deadline = System.nanoTime() + 20_000_000_000
        while (ports.isEmpty()) {
            check(System.nanoTime() < deadline) { "The seeder has not reached the tracker" }
            Thread.sleep(50)
        }
        proxy?.let { thread(isDaemon = true) { forward(it, ports.single()) } }
    }

    private fun forward(from: ServerSocket, port: Int) {
        while (true) {
            val client = runCatching { from.accept() }.getOrNull() ?: return
            val seeder = Socket("127.0.0.1", port)
            thread(isDaemon = true) {
                runCatching { client.getInputStream().copyTo(seeder.getOutputStream()) }
                Thread.sleep(lagMillis)
                seeder.close()
            }
            thread(isDaemon = true) {
                runCatching { seeder.getInputStream().copyTo(client.getOutputStream()) }
                client.close()
            }
        }
    }

    /**
     * Файл .torrent. TorrentBuilder і типове сховище libtorrent тут не годяться: вони
     * назавжди перехоплюють SIGSEGV, на якому тримається сама JVM, і процес падає.
     * Рушій на Linux та Android працює через POSIX і цього не робить.
     */
    private fun describe(announce: String): ByteArray {
        val hashes = ByteArrayOutputStream()
        video.inputStream().use { input ->
            while (true) {
                val piece = input.readNBytes(PIECE_BYTES)
                if (piece.isEmpty()) break
                hashes.write(MessageDigest.getInstance("SHA-1").digest(piece))
            }
        }
        fun text(value: String) = value.toByteArray().let { "${it.size}:".toByteArray() + it }
        fun number(value: Any) = "i${value}e".toByteArray()
        return "d".toByteArray() + text("announce") + text(announce) + text("info") + "d".toByteArray() +
            text("length") + number(video.length()) + text("name") + text(video.name) +
            text("piece length") + number(PIECE_BYTES) +
            text("pieces") + "${hashes.size()}:".toByteArray() + hashes.toByteArray() +
            text("private") + number(1) + "e".toByteArray() +
            (webSeed?.let { text("url-list") + text(it) } ?: ByteArray(0)) + "e".toByteArray()
    }

    override fun close() {
        proxy?.close()
        session.stop()
        tracker.stop(0)
        secure?.stop(0)
    }

    private companion object {
        const val PIECE_BYTES = 256 * 1024
    }
}
