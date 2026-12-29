package io.github.otantalum.toloka_client

import org.junit.jupiter.api.io.TempDir
import com.sun.net.httpserver.HttpsConfigurator
import com.sun.net.httpserver.HttpsServer
import java.io.File
import java.io.InputStream
import java.io.RandomAccessFile
import java.net.HttpURLConnection
import java.net.InetAddress
import java.net.InetSocketAddress
import java.net.URI
import java.security.KeyStore
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicInteger
import javax.net.ssl.HttpsURLConnection
import javax.net.ssl.KeyManagerFactory
import javax.net.ssl.SSLContext
import javax.net.ssl.TrustManagerFactory
import kotlin.concurrent.thread
import kotlin.test.Test
import kotlin.test.assertContentEquals
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertTrue

private const val MB = 1024L * 1024

class TorrentStreamerTest {
    @TempDir lateinit var root: File

    private fun streamer(maxBytes: Long = Long.MAX_VALUE, relayTrackers: Boolean = false) = TorrentStreamer(
        File(root, "torrents"), File(root, "last-video"),
        spareBytes = 0, maxBytes = maxBytes, relayTrackers = relayTrackers,
    )

    private fun TorrentStreamer.start(torrent: ByteArray): String {
        val video = open(torrent, null, supersede()).single()
        return stream(video["index"] as Int, emptyList())
    }

    private fun request(url: String, range: String? = null) =
        (URI(url).toURL().openConnection() as HttpURLConnection).apply {
            readTimeout = 30_000
            if (range != null) setRequestProperty("Range", "bytes=$range")
        }

    /** Порівнює потік із файлом від [from], не тримаючи його в пам'яті. */
    private fun assertSame(expected: File, from: Long, actual: InputStream, onBlock: (Long) -> Unit = {}) {
        RandomAccessFile(expected, "r").use { file ->
            file.seek(from)
            var position = from
            while (true) {
                val block = actual.readNBytes(MB.toInt())
                if (block.isEmpty()) break
                val original = ByteArray(block.size).also(file::readFully)
                assertContentEquals(original, block, "після байта $position")
                position += block.size
                onBlock(position)
            }
            assertEquals(expected.length(), position)
        }
    }

    @Test
    fun `потік під час завантаження збігається з файлом, а потім відкривається з кешу`() {
        val seed = Swarm(File(root, "seed"), 24 * MB + 12_345)
        val streamer = streamer()
        seed.use {
            val url = streamer.start(seed.torrent)
            assertSame(seed.video, 0, request(url).inputStream)
            waitUntil { streamer.stats()["progress"] == 1.0 }
            streamer.close()
        }
        // Роздавача вже немає: усе має бути на диску.
        val url = streamer.start(seed.torrent)
        assertEquals(1.0, streamer.stats()["progress"])
        assertSame(seed.video, 0, request(url).inputStream)
        streamer.clearCache()
        assertTrue(File(root, "last-video").walk().none { it.isFile })
    }

    @Test
    fun `після перемотування йдуть байти нового місця`() = Swarm(File(root, "seed"), 40 * MB).use { seed ->
        val streamer = streamer()
        val url = streamer.start(seed.torrent)
        val first = request(url).inputStream
        first.readNBytes(1000)
        for (from in listOf(30 * MB + 7, 5 * MB + 1, 39 * MB)) {
            val response = request(url, "$from-")
            assertEquals(206, response.responseCode)
            assertEquals("bytes $from-${40 * MB - 1}/${40 * MB}", response.getHeaderField("Content-Range"))
            val expected = ByteArray(300_000)
            RandomAccessFile(seed.video, "r").use { it.seek(from); it.readFully(expected) }
            assertContentEquals(expected, response.inputStream.readNBytes(expected.size))
            response.disconnect()
        }
        assertEquals(416, request(url, "${40 * MB}-").responseCode)
        assertEquals(404, request(url.substringBeforeLast('/') + "/other").responseCode)
        streamer.close()
    }

    @Test
    fun `завеликий файл іде відрізками й не займає більше дозволеного`() =
        Swarm(File(root, "seed"), 300 * MB).use { seed ->
            val limit = 200 * MB
            val streamer = streamer(limit)
            val url = streamer.start(seed.torrent)
            assertEquals(true, streamer.stats()["chunked"])
            var largest = 0L
            assertSame(seed.video, 0, request(url).inputStream) {
                if (it % (20 * MB) == 0L) largest = maxOf(largest, diskUsage(File(root, "torrents")))
            }
            // Запас на кінець файлу з індексом і службові файли.
            assertTrue(largest in 1..limit + 16 * MB, "зайнято ${largest / MB} МБ")
            // Початок уже видалено, але повернутися до нього можна.
            val again = request(url, "0-999").inputStream.readBytes()
            assertContentEquals(seed.video.inputStream().use { it.readNBytes(1000) }, again)
            streamer.close()
            assertTrue(File(root, "torrents").walk().none { it.isFile })
        }

    @Test
    fun `наступні відрізки йдуть від відомих роздавачів, навіть коли трекер мовчить`() =
        Swarm(File(root, "seed"), 220 * MB).use { seed ->
            val streamer = streamer(200 * MB)
            assertSame(seed.video, 0, request(streamer.start(seed.torrent)).inputStream) { seed.refusal = "down" }
            streamer.close()
        }

    @Test
    fun `наступні відрізки не чекають, доки роздавач помітить закрите з'єднання`() =
        Swarm(File(root, "seed"), 220 * MB, lagMillis = 500).use { seed ->
            val streamer = streamer(200 * MB)
            assertSame(seed.video, 0, request(streamer.start(seed.torrent)).inputStream)
            streamer.close()
        }

    @Test
    fun `адреса учасника розбирається зі схемою і без неї`() {
        for (ip in listOf("tcp://10.0.0.1:51413", "10.0.0.1:51413")) {
            val endpoint = PieceStore.endpointOf(ip)!!
            assertEquals("10.0.0.1", endpoint.address().toString())
            assertEquals(51413, endpoint.port())
        }
        assertEquals("2001:db8::1", PieceStore.endpointOf("tcp://[2001:db8::1]:51413")!!.address().toString())
        assertEquals(null, PieceStore.endpointOf("example"))
    }

    @Test
    fun `докачане до аварійного завершення не качається знову`() {
        val seed = Swarm(File(root, "seed"), 24 * MB)
        seed.use {
            val crashed = streamer()
            request(crashed.start(seed.torrent)).inputStream.readAllBytes()
            waitUntil { crashed.stats()["progress"] == 1.0 }
            crashed.saveCheckpoint()
            // Тут процес зник би без close().
            crashed.pause()
        }
        val next = streamer()
        next.recover()
        next.start(seed.torrent)
        assertEquals(1.0, next.stats()["progress"])
        next.close()
    }

    @Test
    fun `мертва роздача не затримує наступного фільму`() = Swarm(File(root, "seed"), 2 * MB).use { seed ->
        val streamer = streamer()
        val worker = Executors.newSingleThreadExecutor()
        val dead = "magnet:?xt=urn:btih:${"0123456789".repeat(4)}"
        val first = streamer.supersede()
        val searching = worker.submit { assertEquals("cancelled", codeOf { streamer.open(null, dead, first) }) }
        // Ще один торент скасовано, поки він чекав у черзі.
        val second = streamer.supersede()
        val waiting = worker.submit { assertEquals("cancelled", codeOf { streamer.open(null, dead, second) }) }
        Thread.sleep(2000)
        val started = System.nanoTime()
        val ticket = streamer.supersede()
        val videos = worker.submit<List<Map<String, Any>>> { streamer.open(seed.torrent, null, ticket) }
        assertEquals("Фільм.mkv", videos.get(10, TimeUnit.SECONDS).single()["name"])
        assertTrue(System.nanoTime() - started < 10_000_000_000)
        searching.get()
        waiting.get()
        worker.submit { streamer.close() }.get()
        worker.shutdown()
    }

    @Test
    fun `трекер з https питає система, а не libtorrent`() {
        val tls = selfSigned()
        val usual = HttpsURLConnection.getDefaultSSLSocketFactory()
        Swarm(File(root, "seed"), 2 * MB, tls).use { seed ->
            val streamer = streamer(relayTrackers = true)
            // Система не довіряє сертифікату: причину має бути видно.
            streamer.start(seed.torrent)
            waitUntil { "SSLHandshakeException" in streamer.stats()["tracker"].toString() }
            assertEquals(emptySet(), seed.secureAgents)

            HttpsURLConnection.setDefaultSSLSocketFactory(tls.socketFactory)
            try {
                assertSame(seed.video, 0, request(streamer.start(seed.torrent)).inputStream)
                assertTrue(seed.secureAgents.single().startsWith("libtorrent/"))
                streamer.close()
            } finally {
                HttpsURLConnection.setDefaultSSLSocketFactory(usual)
            }
        }
    }

    @Test
    fun `фільм качається з вебджерела через https, навіть коли його ніхто не роздає`() {
        val tls = selfSigned()
        val usual = HttpsURLConnection.getDefaultSSLSocketFactory()
        val requests = AtomicInteger()
        val directory = File(root, "seed")
        // Як Internet Archive: перша адреса лише переспрямовує на сервер із файлом.
        val site = HttpsServer.create(InetSocketAddress(InetAddress.getByName("127.0.0.1"), 0), 0)
        site.httpsConfigurator = HttpsConfigurator(tls)
        site.executor = Executors.newCachedThreadPool()
        site.createContext("/download/") { exchange ->
            exchange.responseHeaders.add("Location", "/items/" + exchange.requestURI.rawPath.removePrefix("/download/"))
            exchange.sendResponseHeaders(302, -1)
            exchange.close()
        }
        site.createContext("/items/") { exchange ->
            requests.incrementAndGet()
            val file = File(directory, exchange.requestURI.path.removePrefix("/items/"))
            val (from, to) = exchange.requestHeaders.getFirst("Range").removePrefix("bytes=").split('-').map(String::toLong)
            val body = RandomAccessFile(file, "r").use { it.seek(from); ByteArray((to - from + 1).toInt()).also(it::readFully) }
            exchange.responseHeaders.add("Content-Range", "bytes $from-$to/${file.length()}")
            exchange.sendResponseHeaders(206, body.size.toLong())
            exchange.responseBody.use { it.write(body) }
        }
        site.start()
        HttpsURLConnection.setDefaultSSLSocketFactory(tls.socketFactory)
        try {
            val seed = Swarm(directory, 20 * MB, webSeed = "https://127.0.0.1:${site.address.port}/download/")
            // Лишається тільки вебджерело.
            seed.close()
            val streamer = streamer()
            assertSame(seed.video, 0, request(streamer.start(seed.torrent)).inputStream)
            assertTrue(requests.get() > 0)
            streamer.close()
        } finally {
            HttpsURLConnection.setDefaultSSLSocketFactory(usual)
            site.stop(0)
        }
    }

    @Test
    fun `у magnet підмінюються лише трекери з https`() = TrackerRelay().use { relay ->
        val wrapped = relay.wrapMagnet("magnet:?xt=urn:btih:abc&tr=udp%3A%2F%2Fa.b%3A1&tr=https%3A%2F%2Fa.b%2Fannounce%2Fkey&dn=x")
        assertTrue(wrapped.startsWith("magnet:?xt=urn:btih:abc&tr=udp%3A%2F%2Fa.b%3A1&tr=http%3A%2F%2F127.0.0.1%3A"), wrapped)
        assertTrue(wrapped.endsWith("&dn=x") && "key" !in wrapped, wrapped)
    }

    @Test
    fun `відмову трекера видно`() = Swarm(File(root, "seed"), 2 * MB).use { seed ->
        seed.refusal = "Client is not allowed"
        val streamer = streamer()
        streamer.start(seed.torrent)
        waitUntil { streamer.stats()["tracker"] == "Client is not allowed" }
        streamer.close()
    }

    /** Сертифікат для 127.0.0.1, якому довіряє лише цей же контекст. */
    private fun selfSigned(): SSLContext {
        val password = "password".toCharArray()
        val file = File(root, "tracker.p12")
        val process = ProcessBuilder(
            File(System.getProperty("java.home"), "bin/keytool").path, "-genkeypair", "-alias", "tracker",
            "-keyalg", "EC", "-dname", "CN=127.0.0.1", "-ext", "SAN=ip:127.0.0.1", "-ext", "BC=ca:true",
            "-storetype", "PKCS12", "-keystore", file.path, "-storepass", String(password),
        ).redirectErrorStream(true).start()
        val output = process.inputReader().readText()
        check(process.waitFor() == 0) { output }
        val store = KeyStore.getInstance(file, password)
        val keys = KeyManagerFactory.getInstance(KeyManagerFactory.getDefaultAlgorithm()).apply { init(store, password) }
        val trusted = KeyStore.getInstance("PKCS12").apply {
            load(null)
            setCertificateEntry("tracker", store.getCertificate("tracker"))
        }
        val trust = TrustManagerFactory.getInstance(TrustManagerFactory.getDefaultAlgorithm()).apply { init(trusted) }
        return SSLContext.getInstance("TLS").apply { init(keys.keyManagers, trust.trustManagers, null) }
    }

    private fun codeOf(action: () -> Unit) = assertFailsWith<StreamException> { action() }.code

    private fun waitUntil(condition: () -> Boolean) {
        val deadline = System.nanoTime() + 20_000_000_000
        while (!condition()) {
            check(System.nanoTime() < deadline) { "Timed out" }
            Thread.sleep(100)
        }
    }

    /** Файли розріджені, тож їхня довжина не каже, скільки місця зайнято. */
    private fun diskUsage(directory: File): Long {
        val process = ProcessBuilder("du", "-sk", directory.path).start()
        thread(isDaemon = true) { process.errorStream.readAllBytes() }
        return process.inputReader().readLine().substringBefore('\t').toLong() * 1024
    }
}
