package io.github.otantalum.toloka_client

import java.io.IOException
import java.net.HttpURLConnection
import java.net.InetAddress
import java.net.ServerSocket
import java.net.Socket
import java.net.URI
import java.net.URLDecoder
import java.net.URLEncoder
import java.util.UUID
import java.util.concurrent.ConcurrentHashMap
import kotlin.concurrent.thread

/**
 * Питає https-трекери й вебджерела замість libtorrent, через захищене з'єднання
 * самої системи.
 *
 * OpenSSL усередині libtorrent не має сертифікатів Android. Вказати їх через
 * SSL_CERT_FILE не допомогло: на планшеті лишалося «unspecified system error».
 * Тож libtorrent отримує адресу на 127.0.0.1, а справжню знає лише цей клас.
 */
class TrackerRelay : AutoCloseable {
    private val socket = ServerSocket(0, 8, InetAddress.getByName("127.0.0.1"))
    private val trackers = ConcurrentHashMap<String, String>()

    /** Вебджерела: файли торента, які роздає звичайний сайт. */
    private val seeds = ConcurrentHashMap<String, String>()

    /** Куди сайт переспрямував запит до файлу: інакше це робив би кожен блок. */
    private val moved = ConcurrentHashMap<String, String>()

    init {
        thread(isDaemon = true, name = "tracker-relay") {
            while (true) {
                val client = try { socket.accept() } catch (_: IOException) { break }
                thread(isDaemon = true, name = "tracker-request") {
                    // libtorrent міг уже відмовитися від запиту.
                    runCatching { client.use(::serve) }
                }
            }
        }
    }

    /** Адреса для libtorrent. Усе, крім https, лишається як є. */
    fun wrap(tracker: String): String {
        if (!tracker.startsWith("https://", ignoreCase = true)) return tracker
        // За випадковим шляхом інші застосунки на пристрої не дістануться трекера.
        // Локальні адреси libtorrent приймає, лише якщо шлях починається з /announce.
        val path = "/announce/${UUID.randomUUID()}"
        trackers[path] = tracker
        return "http://127.0.0.1:${socket.localPort}$path"
    }

    /**
     * Адреса вебджерела для libtorrent. Наприклад, Internet Archive віддає файли через
     * https і переспрямовує на інші сервери, а сертифікати перевіряє лише система.
     */
    fun wrapSeed(url: String): String {
        if (!url.startsWith("http://", ignoreCase = true) && !url.startsWith("https://", ignoreCase = true)) return url
        val id = UUID.randomUUID().toString()
        seeds[id] = url.removeSuffix("/")
        return "http://127.0.0.1:${socket.localPort}$SEED$id" + if (url.endsWith("/")) "/" else ""
    }

    /** Те саме для трекерів усередині [magnet]. */
    fun wrapMagnet(magnet: String): String = TRACKER.replace(magnet) {
        val (name, value) = it.destructured
        name + URLEncoder.encode(wrap(URLDecoder.decode(value, "UTF-8")), "UTF-8")
    }

    /** Уже розпочаті запити завершуються самі: трекер має почути, що ми пішли. */
    override fun close() = socket.close()

    private fun serve(client: Socket) {
        client.soTimeout = TIMEOUT_MILLIS
        val reader = client.getInputStream().bufferedReader(Charsets.ISO_8859_1)
        // Блоки файлу libtorrent просить один за одним через те саме з'єднання.
        while (true) {
            val target = reader.readLine()?.split(' ')?.getOrNull(1) ?: return
            val headers = HashMap<String, String>()
            while (true) {
                val line = reader.readLine() ?: return
                if (line.isEmpty()) break
                headers[line.substringBefore(':').lowercase()] = line.substringAfter(':').trim()
            }
            if (!target.startsWith(SEED)) return announce(client, target, headers["user-agent"])
            if (!download(client, target, headers)) return
            client.soTimeout = IDLE_MILLIS
        }
    }

    /** Віддає шматок файлу з вебджерела. false — з'єднання треба закрити. */
    private fun download(client: Socket, target: String, headers: Map<String, String>): Boolean {
        val out = client.getOutputStream()
        val id = target.removePrefix(SEED).substringBefore('/')
        val source = seeds[id]?.plus(target.removePrefix(SEED + id))
        if (source == null) {
            out.write("HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n".toByteArray())
            return false
        }
        val connection = try {
            fetch(source, headers)
        } catch (_: IOException) {
            moved -= source
            out.write("HTTP/1.1 503 Service Unavailable\r\nContent-Length: 0\r\nConnection: close\r\n\r\n".toByteArray())
            return false
        }
        val code = connection.responseCode
        val length = connection.contentLengthLong
        if (code >= 400 || length < 0) {
            moved -= source
            connection.disconnect()
            val status = if (code >= 400) code else 502
            out.write("HTTP/1.1 $status Failed\r\nContent-Length: 0\r\nConnection: close\r\n\r\n".toByteArray())
            return false
        }
        val range = connection.getHeaderField("Content-Range")?.let { "Content-Range: $it\r\n" }.orEmpty()
        out.write("HTTP/1.1 $code OK\r\nContent-Length: $length\r\n${range}Connection: keep-alive\r\n\r\n".toByteArray())
        // Обрив посередині видно libtorrent за закритим з'єднанням.
        val sent = connection.inputStream.use { it.copyTo(out) }
        out.flush()
        return sent == length
    }

    private fun fetch(source: String, headers: Map<String, String>): HttpURLConnection {
        var url = moved[source] ?: source
        repeat(MAX_REDIRECTS) {
            val connection = URI(url).toURL().openConnection() as HttpURLConnection
            connection.connectTimeout = TIMEOUT_MILLIS
            connection.readTimeout = TIMEOUT_MILLIS
            connection.instanceFollowRedirects = false
            // Інакше система могла б стиснути відповідь, і довжина не збіглася б.
            connection.setRequestProperty("Accept-Encoding", "identity")
            headers["range"]?.let { connection.setRequestProperty("Range", it) }
            headers["user-agent"]?.let { connection.setRequestProperty("User-Agent", it) }
            val location = connection.takeIf { it.responseCode in 300..399 }?.getHeaderField("Location")
            if (location == null) {
                moved[source] = url
                return connection
            }
            connection.disconnect()
            url = URI(url).resolve(location).toString()
        }
        throw IOException("Too many redirects")
    }

    private fun announce(client: Socket, target: String, agent: String?) {
        val tracker = trackers[target.substringBefore('?')]
        val out = client.getOutputStream()
        if (tracker == null) {
            out.write("HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n".toByteArray())
            return
        }
        val answer = try {
            ask(tracker + (if ('?' in tracker) '&' else '?') + target.substringAfter('?', ""), agent)
        } catch (e: IOException) {
            // Повідомлення не містить адреси з ключем: у ньому щонайбільше назва сервера.
            refusal("${e.javaClass.simpleName}: ${e.message}")
        }
        out.write("HTTP/1.1 200 OK\r\nContent-Length: ${answer.size}\r\nConnection: close\r\n\r\n".toByteArray())
        out.write(answer)
        out.flush()
    }

    private fun ask(url: String, agent: String?): ByteArray {
        val connection = URI(url).toURL().openConnection() as HttpURLConnection
        connection.connectTimeout = TIMEOUT_MILLIS
        connection.readTimeout = TIMEOUT_MILLIS
        // Ключ із адреси не має потрапити на інший сервер.
        connection.instanceFollowRedirects = false
        // Трекер бачить той самий торент-клієнт, що й без посередника.
        agent?.let { connection.setRequestProperty("User-Agent", it) }
        try {
            val code = connection.responseCode
            val stream = if (code < 400) connection.inputStream else connection.errorStream
            val body = stream?.use { it.readBytes() } ?: ByteArray(0)
            // Відповідь трекера — завжди словник bencode, навіть відмова.
            return if (body.firstOrNull() == 'd'.code.toByte()) body else refusal("HTTP $code")
        } finally {
            connection.disconnect()
        }
    }

    private fun refusal(reason: String): ByteArray {
        val text = reason.toByteArray()
        return "d14:failure reason${text.size}:".toByteArray() + text + "e".toByteArray()
    }

    private companion object {
        const val TIMEOUT_MILLIS = 15_000

        /** Між блоками файлу libtorrent може й помовчати. */
        const val IDLE_MILLIS = 120_000
        const val MAX_REDIRECTS = 5
        const val SEED = "/seed/"
        val TRACKER = Regex("([?&]tr(?:\\.\\d+)?=)([^&]+)")
    }
}
