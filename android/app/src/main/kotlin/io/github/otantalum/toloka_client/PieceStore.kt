package io.github.otantalum.toloka_client

import org.libtorrent4j.AddTorrentParams
import org.libtorrent4j.ErrorCode
import org.libtorrent4j.Priority
import org.libtorrent4j.SessionHandle
import org.libtorrent4j.SessionManager
import org.libtorrent4j.TcpEndpoint
import org.libtorrent4j.TorrentFlags
import org.libtorrent4j.TorrentHandle
import org.libtorrent4j.TorrentStatus
import org.libtorrent4j.swig.bitfield
import org.libtorrent4j.swig.error_code
import java.io.File
import java.util.BitSet
import kotlin.concurrent.thread

/**
 * Завантажує один файл торента по порядку.
 *
 * Якщо файл уміщується на диску, він качається цілком. Інакше завантаження йде
 * відрізками: наступний готується заздалегідь, переглянутий видаляється.
 * Кожен відрізок — окреме додавання торента зі своєю текою. Тому libtorrent
 * ніколи не вважає наявними видалені дані й не роздає їх іншим.
 */
class PieceStore(
    private val session: SessionManager,
    private val params: AddTorrentParams,
    private val fileIndex: Int,
    private val root: File,
    private val cache: VideoCache,
) {
    private class Segment(val from: Int, val to: Int, val wanted: BitSet, val directory: File) {
        val have = BitSet()
    }

    private val files = params.torrentInfo.files()
    private val pieceCount = params.torrentInfo.numPieces()
    val pieceLength = params.torrentInfo.pieceLength().toLong()
    val fileOffset = files.fileOffset(fileIndex)
    val fileSize = files.fileSize(fileIndex)
    private val firstPiece = (fileOffset / pieceLength).toInt()
    private val lastPiece = ((fileOffset + fileSize - 1) / pieceLength).toInt()
    private val deadlinePieces = (DEADLINE_BYTES / pieceLength).toInt().coerceIn(4, 64)

    private val chunked: Boolean
    private val chunkPieces: Int
    private val capacityPieces: Int

    private val stored = mutableListOf<Segment>()
    private var active: Segment? = null
    private var handle: TorrentHandle? = null
    private var peers = emptyList<TcpEndpoint>()
    private var position = firstPiece
    private var counter = 0
    private var urgentPiece = -1
    private var lead = BitSet()
    private var leadDeadline = 0L
    private var closed = false
    private var error: String? = null
    private val cacheKey = "${params.torrentInfo.infoHash().toHex()}:$fileIndex"
    private var resumed: BitSet? = null

    init {
        val directory = segmentDirectory()
        resumed = cache.take(cacheKey, directory)
        val cached = (resumed?.cardinality() ?: 0) * pieceLength
        chunked = root.usableSpace - SPARE_BYTES + cached < fileSize
        if (chunked && resumed != null) {
            directory.deleteRecursively()
            resumed = null
        }
        val free = (root.usableSpace - SPARE_BYTES).coerceAtLeast(0)
        capacityPieces = (free / pieceLength).coerceAtMost(Int.MAX_VALUE.toLong()).toInt()
        if (chunked && (free < MIN_CHUNKED_BYTES || capacityPieces < MIN_CHUNKED_PIECES)) {
            val needed = maxOf(MIN_CHUNKED_BYTES, MIN_CHUNKED_PIECES * pieceLength) + SPARE_BYTES
            throw StreamException("no_space", mapOf("needed" to needed, "free" to root.usableSpace))
        }
        // Чверть місця на відрізок: переглянутий, поточний і два наперед.
        chunkPieces =
            if (chunked) (minOf(free / 4, MAX_CHUNK_BYTES) / pieceLength).toInt().coerceAtLeast(2)
            else lastPiece - firstPiece + 1
        start(firstPiece, required = true)
        thread(isDaemon = true, name = "torrent-chunks") {
            while (tick()) Thread.sleep(200)
        }
    }

    /** Файл, у якому вже лежить перевірена частина, або null. */
    @Synchronized
    fun fileWith(piece: Int): File? {
        if (closed) return null
        val segment = active?.takeIf { handle!!.havePiece(piece) }
            ?: stored.firstOrNull { it.have[piece] }
            ?: return null
        return File(files.filePath(fileIndex, segment.directory.path))
    }

    /** Плеєр читає [piece]: качати її та наступні першими. */
    @Synchronized
    fun demand(piece: Int) {
        if (closed) return
        position = piece
        if (fileWith(piece) == null && active?.wanted?.get(piece) != true) start(piece, required = true)
        val segment = active ?: return
        if (!lead.isEmpty && !lead[piece] && !handle!!.havePiece(piece)) finishLead(segment)
        // Повторне встановлення відсувало б термін, і частина лишалася б за повільним учасником.
        if (piece == urgentPiece) return
        urgentPiece = piece
        for (i in 0 until deadlinePieces) {
            val next = piece + i
            // Термін вмикає завантаження частини, тож решту до часу не чіпаємо.
            if (!lead.isEmpty && !lead[next]) continue
            if (segment.wanted[next] && !handle!!.havePiece(next)) handle!!.setPieceDeadline(next, i * 500)
        }
    }

    /** Після перемотування старі терміни лише відбирали б швидкість. */
    @Synchronized
    fun seek() {
        handle?.clearPieceDeadlines()
        urgentPiece = -1
    }

    @Synchronized
    fun stats(): Map<String, Any?> {
        val status = handle?.status(TorrentHandle.QUERY_PIECES)
        val have = BitSet()
        stored.forEach { have.or(it.have) }
        status?.let { have.or(piecesOf(it)) }
        val ahead = have.nextClearBit(position).coerceAtMost(lastPiece + 1) - position
        if (root.usableSpace < STOP_FREE_BYTES) error = "no_space"
        if (status?.errorCode()?.isError == true) error = "failed"
        return mapOf(
            "downloadRate" to (status?.downloadPayloadRate() ?: 0),
            "peers" to (status?.numPeers() ?: 0),
            "progress" to have.get(firstPiece, lastPiece + 1).cardinality().toDouble() / (lastPiece - firstPiece + 1),
            "chunked" to chunked,
            "ahead" to ahead * pieceLength,
            "error" to error,
        )
    }

    @Synchronized
    fun close() {
        if (closed) return
        if (!chunked) freeze()
        closed = true
    }

    /** Після зупинки сесії лишає файл у кеші, щоб не качати його знову. */
    fun keep() {
        val segment = stored.singleOrNull()?.takeIf { !chunked } ?: return
        cache.put(cacheKey, segment.directory, segment.have)
    }

    private fun segmentDirectory() = File(root, "chunk-$counter")

    /** Готує наступний відрізок, щойно поточний докачано. */
    @Synchronized
    private fun tick(): Boolean {
        if (closed) return false
        if (!chunked && lead.isEmpty) return true
        val segment = active
        if (segment != null) {
            val have = piecesOf(handle!!.status(TorrentHandle.QUERY_PIECES))
            if (!lead.isEmpty) {
                lead.andNot(have)
                if (!lead.isEmpty && System.nanoTime() < leadDeadline) return true
                finishLead(segment)
            }
            if (!chunked) return true
            val missing = (segment.wanted.clone() as BitSet).apply { andNot(have) }
            if (!missing.isEmpty) return true
        }
        var next = position
        while (next <= lastPiece && fileWith(next) != null) next++
        if (next <= lastPiece && next < position + 2 * chunkPieces) start(next, required = false)
        return true
    }

    private fun start(from: Int, required: Boolean) {
        val to = minOf(from + chunkPieces - 1, lastPiece)
        val wanted = BitSet()
        for (piece in from..to) if (fileWith(piece) == null) wanted.set(piece)
        if (from == firstPiece) {
            // У кінці файлу часто лежить індекс контейнера, плеєр просить його одразу.
            val tail = (TAIL_BYTES / pieceLength).toInt().coerceAtLeast(1)
            for (piece in maxOf(firstPiece, lastPiece - tail + 1)..lastPiece) if (fileWith(piece) == null) wanted.set(piece)
        }
        freeze()
        if (!makeRoom(wanted.cardinality(), required)) return

        val directory = segmentDirectory().apply { mkdirs() }
        counter++
        resumed?.let { have ->
            val bits = bitfield(pieceCount)
            for (piece in have.stream()) bits.set_bit(piece)
            params.swig().set_have_pieces(bits)
            resumed = null
        }
        params.savePath = directory.path
        // Файли з пріоритетом 0 libtorrent пише у службовий .parts.
        params.filePriorities(
            Array(files.numFiles()) { if (it == fileIndex) Priority.DEFAULT else Priority.IGNORE },
        )
        params.peers(peers)
        val code = ErrorCode(error_code())
        val added = SessionHandle(session.swig()).addTorrent(params, code)
        if (code.isError) {
            error = "failed"
            return
        }
        added.unsetFlags(TorrentFlags.AUTO_MANAGED)
        added.setFlags(TorrentFlags.SEQUENTIAL_DOWNLOAD)
        lead = if (required) leadOf(from, wanted) else BitSet()
        leadDeadline = System.nanoTime() + LEAD_TIMEOUT_NANOS
        prioritize(added, if (lead.isEmpty) wanted else lead)
        for (piece in intArrayOf(from, lastPiece)) if (wanted[piece]) added.setPieceDeadline(piece, 0)
        added.resume()
        active = Segment(from, to, wanted, directory)
        handle = added
        urgentPiece = -1
    }

    /**
     * Без цих частин плеєр не почне відтворення. Поки їх немає, решту не качаємо:
     * тоді ті самі блоки просять у кількох учасників і не чекають на повільного.
     */
    private fun leadOf(from: Int, wanted: BitSet): BitSet {
        val count = (LEAD_BYTES / pieceLength).toInt().coerceAtLeast(1)
        return BitSet().apply {
            set(from, from + count)
            if (from == firstPiece) set(maxOf(firstPiece, lastPiece - count + 1), lastPiece + 1)
            and(wanted)
        }
    }

    private fun finishLead(segment: Segment) {
        lead.clear()
        prioritize(handle!!, segment.wanted)
        urgentPiece = -1
    }

    private fun prioritize(target: TorrentHandle, pieces: BitSet) =
        target.prioritizePieces(Array(pieceCount) { if (pieces[it]) Priority.DEFAULT else Priority.IGNORE })

    /** Від'єднує поточний відрізок від libtorrent, лишаючи докачане на диску. */
    private fun freeze() {
        val segment = active ?: return
        val current = handle!!
        segment.have.or(piecesOf(current.status(TorrentHandle.QUERY_PIECES)))
        // З відомими учасниками наступний відрізок стартує без нового пошуку.
        peers = current.peerInfo().mapNotNull { peer ->
            runCatching {
                val address = peer.ip()
                TcpEndpoint(address.substringBeforeLast(':').trim('[', ']'), address.substringAfterLast(':').toInt())
            }.getOrNull()
        }
        session.remove(current)
        active = null
        handle = null
        if (segment.have.isEmpty) segment.directory.deleteRecursively() else stored += segment
    }

    private fun makeRoom(pieces: Int, required: Boolean): Boolean {
        if (!chunked) return true
        while (stored.sumOf { it.have.cardinality() } + pieces > capacityPieces) {
            val victim = stored.filter { it.to < position }.minByOrNull { it.to }
                ?: stored.takeIf { required }?.maxByOrNull { it.from }
                ?: return false
            victim.directory.deleteRecursively()
            stored -= victim
        }
        return true
    }

    private fun piecesOf(status: TorrentStatus): BitSet {
        val pieces = status.pieces()
        val result = BitSet()
        for (piece in firstPiece..minOf(lastPiece, pieces.size() - 1)) if (pieces.getBit(piece)) result.set(piece)
        return result
    }

    private companion object {
        const val MB = 1024L * 1024
        const val SPARE_BYTES = 300 * MB
        const val STOP_FREE_BYTES = 100 * MB
        const val MIN_CHUNKED_BYTES = 200 * MB
        const val MIN_CHUNKED_PIECES = 8
        const val MAX_CHUNK_BYTES = 1024 * MB
        const val DEADLINE_BYTES = 32 * MB
        const val TAIL_BYTES = 8 * MB
        const val LEAD_BYTES = 1 * MB
        const val LEAD_TIMEOUT_NANOS = 10_000_000_000L
    }
}
