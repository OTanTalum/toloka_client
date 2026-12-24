package io.github.otantalum.toloka_client

import java.io.File
import java.io.IOException
import java.io.RandomAccessFile
import java.net.InetAddress
import java.net.ServerSocket
import java.net.Socket
import java.net.SocketTimeoutException
import java.util.UUID
import java.util.concurrent.ConcurrentHashMap
import kotlin.concurrent.thread

/** HTTP на 127.0.0.1 з підтримкою Range. Чекає, доки [store] докачає потрібне. */
class StreamServer(private val store: PieceStore) {
    private val socket = ServerSocket(0, 8, InetAddress.getByName("127.0.0.1"))
    // Випадковий шлях не дає іншим застосункам на пристрої читати потік.
    private val path = "/${UUID.randomUUID()}"
    val url = "http://127.0.0.1:${socket.localPort}$path"

    /** Після перемотування важить лише нове з'єднання плеєра. */
    @Volatile private var latest: Socket? = null
    private val clients = ConcurrentHashMap<Socket, Thread>()

    init {
        thread(isDaemon = true, name = "torrent-http") {
            while (true) {
                val client = try { socket.accept() } catch (_: IOException) { break }
                val worker = thread(start = false, isDaemon = true, name = "torrent-client") {
                    try {
                        client.use(::serve)
                    } catch (_: IOException) {
                        // Плеєр закрив з'єднання.
                    } finally {
                        clients.remove(client)
                    }
                }
                clients[client] = worker
                worker.start()
            }
        }
    }

    fun close() {
        latest = null
        socket.close()
        // Windows не перейменує й не видалить теку, поки з неї ще читають.
        val open = HashMap(clients)
        open.keys.forEach { runCatching { it.close() } }
        open.values.forEach { it.join(CLOSE_MILLIS) }
    }

    private fun serve(client: Socket) {
        client.soTimeout = 10_000
        val reader = client.getInputStream().bufferedReader(Charsets.ISO_8859_1)
        val requestLine = reader.readLine()?.split(' ') ?: return
        var range: String? = null
        while (true) {
            val line = reader.readLine() ?: return
            if (line.isEmpty()) break
            if (line.startsWith("range:", ignoreCase = true)) range = line.substringAfter(':').trim()
        }
        val out = client.getOutputStream()
        if (requestLine.getOrNull(1) != path) {
            out.write("HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n".toByteArray())
            return
        }

        val match = range?.let { RANGE.matchEntire(it) }
        val from = match?.groupValues?.get(1)?.toLongOrNull()
        val to = match?.groupValues?.get(2)?.toLongOrNull()
        val start = when {
            from != null -> from
            to != null -> (store.fileSize - to).coerceAtLeast(0)
            else -> 0
        }
        val end = if (from != null && to != null) minOf(to, store.fileSize - 1) else store.fileSize - 1
        if (start > end) {
            out.write(
                ("HTTP/1.1 416 Range Not Satisfiable\r\nContent-Range: bytes */${store.fileSize}\r\n" +
                    "Content-Length: 0\r\nConnection: close\r\n\r\n").toByteArray(),
            )
            return
        }
        val status = if (match != null) "206 Partial Content" else "200 OK"
        out.write(
            ("HTTP/1.1 $status\r\nContent-Type: application/octet-stream\r\nAccept-Ranges: bytes\r\n" +
                (if (match != null) "Content-Range: bytes $start-$end/${store.fileSize}\r\n" else "") +
                "Content-Length: ${end - start + 1}\r\nConnection: close\r\n\r\n").toByteArray(),
        )
        out.flush()
        if (requestLine[0] == "HEAD") return

        latest = client
        store.seek()
        client.soTimeout = 1
        val buffer = ByteArray(64 * 1024)
        var position = start
        while (position <= end) {
            val available = waitFor(client, position) ?: return
            val stop = minOf(end + 1, available.end)
            RandomAccessFile(available.file, "r").use { input ->
                input.seek(position)
                while (position < stop) {
                    val count = input.read(buffer, 0, minOf(buffer.size.toLong(), stop - position).toInt())
                    if (count < 0) throw IOException("Data at $position is missing on disk")
                    out.write(buffer, 0, count)
                    position += count
                }
            }
        }
    }

    /** null — плеєр від'єднався, перемотав або відтворення зупинено. */
    private fun waitFor(client: Socket, position: Long): PieceStore.Available? {
        while (latest === client) {
            store.await(position, WAIT_MILLIS)?.let { return it }
            // Читання одразу помічає закрите з'єднання.
            try {
                if (client.getInputStream().read() < 0) return null
            } catch (_: SocketTimeoutException) {
                // Плеєр досі чекає.
            }
        }
        return null
    }

    private companion object {
        const val WAIT_MILLIS = 100L
        const val CLOSE_MILLIS = 1000L
        val RANGE = Regex("bytes=(\\d*)-(\\d*)")
    }
}
