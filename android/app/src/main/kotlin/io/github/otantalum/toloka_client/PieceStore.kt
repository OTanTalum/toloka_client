package io.github.otantalum.toloka_client

import org.libtorrent4j.AddTorrentParams
import org.libtorrent4j.AlertListener
import org.libtorrent4j.ErrorCode
import org.libtorrent4j.PeerInfo
import org.libtorrent4j.Priority
import org.libtorrent4j.SessionHandle
import org.libtorrent4j.SessionManager
import org.libtorrent4j.SettingsPack
import org.libtorrent4j.TcpEndpoint
import org.libtorrent4j.TorrentFlags
import org.libtorrent4j.TorrentHandle
import org.libtorrent4j.TorrentStatus
import org.libtorrent4j.alerts.Alert
import org.libtorrent4j.alerts.AlertType
import org.libtorrent4j.alerts.BlockFinishedAlert
import org.libtorrent4j.alerts.HashFailedAlert
import org.libtorrent4j.alerts.PieceFinishedAlert
import org.libtorrent4j.alerts.TorrentAlert
import org.libtorrent4j.alerts.TrackerErrorAlert
import org.libtorrent4j.alerts.TrackerReplyAlert
import org.libtorrent4j.swig.bitfield
import org.libtorrent4j.swig.error_code
import org.libtorrent4j.swig.peer_flags_t
import org.libtorrent4j.swig.peer_info
import org.libtorrent4j.swig.settings_pack
import java.io.File
import java.io.RandomAccessFile
import java.util.BitSet
import kotlin.concurrent.thread

/**
 * Завантажує один файл торента по порядку.
 *
 * Якщо файл уміщується на диску й не більший за [maxBytes], він качається цілком.
 * Інакше завантаження йде відрізками: наступні готуються заздалегідь, переглянуті
 * видаляються, а разом вони займають не більше за [maxBytes].
 * Кожен відрізок — окреме додавання торента зі своєю текою. Тому libtorrent
 * ніколи не вважає наявними видалені дані й не роздає їх іншим.
 */
class PieceStore(
    private val session: SessionManager,
    private val params: AddTorrentParams,
    private val fileIndex: Int,
    private val root: File,
    private val cache: VideoCache,
    sideIndexes: List<Int> = emptyList(),
    /** Скільки місця на диску не займати. */
    private val spareBytes: Long,
    /** Скільки місця може зайняти відео. */
    private val maxBytes: Long,
    /** Готує порожній файл, у який libtorrent писатиме з кінця й середини. */
    private val createFile: (File) -> Unit,
) {
    private class Segment(val from: Int, val to: Int, val wanted: BitSet, val directory: File) {
        /** Перевірені частини, які вже повністю на диску. */
        val have = BitSet()

        /** Перевірені частини, чиї блоки ще можуть записуватися, і час перевірки. */
        val verified = HashMap<Int, Long>()

        /** Уже записані на диск блоки частин, які ще качаються. */
        val blocks = HashMap<Int, BitSet>()

        fun nextMissing(from: Int): Int {
            var piece = wanted.nextSetBit(from)
            while (piece >= 0 && have[piece]) piece = wanted.nextSetBit(piece + 1)
            return piece
        }
    }

    /** Байти файлу до [end] можна читати з [file]. */
    class Available(val file: File, val end: Long)

    private val files = params.torrentInfo.files()
    private val side = SideFiles(files, sideIndexes)
    private val pieceCount = params.torrentInfo.numPieces()
    val pieceLength = params.torrentInfo.pieceLength().toLong()
    val fileOffset = files.fileOffset(fileIndex)
    val fileSize = files.fileSize(fileIndex)
    private val firstPiece = (fileOffset / pieceLength).toInt()
    private val lastPiece = ((fileOffset + fileSize - 1) / pieceLength).toInt()
    private val tailStart = maxOf(firstPiece, lastPiece - (TAIL_BYTES / pieceLength).toInt().coerceAtLeast(1) + 1)
    private val deadlinePieces = (DEADLINE_BYTES / pieceLength).toInt().coerceIn(1, 16)

    private val chunked: Boolean
    private val chunkPieces: Int
    private val capacityPieces: Int

    private val stored = mutableListOf<Segment>()
    private var active: Segment? = null

    /** Кінець файлу з індексом контейнера: потрібен для кожного перемотування, тож не видаляється. */
    private var tail: Segment? = null
    private var handle: TorrentHandle? = null
    private var peers = emptyList<TcpEndpoint>()
    private var position = firstPiece
    private var counter = 0
    private var urgentPiece = -1

    /** Частини перед цією поки не качаються: плеєр уже далі. */
    private var focus = firstPiece
    private var lead = BitSet()
    private var leadDeadline = 0L
    private var closed = false
    private var error: String? = null

    /** Чому трекер не дав учасників під час останнього запиту. */
    private var trackerError: String? = null

    // Частина на межі файлів придатна лише з тим самим набором файлів.
    private val cacheKey = (listOf(params.torrentInfo.infoHash().toHex(), fileIndex) + sideIndexes).joinToString(":")
    private var resumed: BitSet? = null

    @Suppress("PLATFORM_CLASS_MAPPED_TO_KOTLIN")
    private val monitor = this as Object
    private var utpTime = System.nanoTime() + UTP_DELAY_NANOS
    private var utpEnabled = false

    /** Доки роздавачів попереднього відрізка пробуємо знову майже одразу. */
    private var reconnectTime: Long? = null

    private val progress = object : AlertListener {
        override fun types() = intArrayOf(
            AlertType.BLOCK_FINISHED.swig(),
            AlertType.PIECE_FINISHED.swig(),
            AlertType.HASH_FAILED.swig(),
            AlertType.TRACKER_ERROR.swig(),
            AlertType.TRACKER_REPLY.swig(),
        )

        override fun alert(alert: Alert<*>) = onProgress(alert as TorrentAlert<*>)
    }

    init {
        val directory = segmentDirectory()
        resumed = cache.take(cacheKey, directory)
        val cached = (resumed?.cardinality() ?: 0) * pieceLength
        chunked = minOf(root.usableSpace - spareBytes + cached, maxBytes) < fileSize
        if (chunked && resumed != null) {
            directory.deleteRecursively()
            resumed = null
        }
        val free = (root.usableSpace - spareBytes).coerceIn(0, maxBytes)
        capacityPieces = (free / pieceLength).coerceAtMost(Int.MAX_VALUE.toLong()).toInt()
        if (chunked && (free < MIN_CHUNKED_BYTES || capacityPieces < MIN_CHUNKED_PIECES)) {
            val needed = maxOf(MIN_CHUNKED_BYTES, MIN_CHUNKED_PIECES * pieceLength) + spareBytes
            throw StreamException("no_space", mapOf("needed" to needed, "free" to root.usableSpace))
        }
        // Чверть місця на відрізок: переглянутий, поточний і два наперед.
        chunkPieces =
            if (chunked) (minOf(free / 4, MAX_CHUNK_BYTES) / pieceLength).toInt().coerceAtLeast(2)
            else lastPiece - firstPiece + 1
        session.addListener(progress)
        start(firstPiece, required = true)
        thread(isDaemon = true, name = "torrent-chunks") {
            while (tick()) Thread.sleep(200)
        }
    }

    /**
     * Що вже можна читати з [offset] файлу. Чекає до [millis], якщо там ще порожньо.
     *
     * Блоки віддаються до перевірки хешу всієї частини: частина буває по 16 МБ,
     * і чекати її цілком довше, ніж показати кадр. Пошкоджений блок libtorrent
     * перекачає, а в кеш потрапляють лише перевірені частини.
     */
    @Synchronized
    fun await(offset: Long, millis: Long): Available? {
        demand(pieceAt(offset))
        availableAt(offset)?.let { return it }
        if (!closed) monitor.wait(millis)
        return availableAt(offset)
    }

    private fun pieceAt(offset: Long) = ((fileOffset + offset) / pieceLength).toInt()

    private fun availableAt(offset: Long): Available? {
        if (closed) return null
        val piece = pieceAt(offset)
        val pieceStart = piece * pieceLength - fileOffset
        directoryWith(piece)?.let { return Available(fileIn(it), pieceStart + pieceLength) }
        val segment = active ?: return null
        val block = ((offset - pieceStart) / BLOCK_BYTES).toInt()
        val end = segment.blocks[piece]?.nextClearBit(block) ?: return null
        return if (end > block) Available(fileIn(segment.directory), pieceStart + end * BLOCK_BYTES) else null
    }

    private fun fileIn(directory: File) = File(files.filePath(fileIndex, directory.path))

    /** Тека, у якій уже лежить перевірена частина, або null. */
    private fun directoryWith(piece: Int): File? =
        active?.takeIf { it.have[piece] }?.directory ?: stored.firstOrNull { it.have[piece] }?.directory

    @Synchronized
    private fun onProgress(alert: TorrentAlert<*>) {
        val segment = active ?: return
        // Запізніле сповіщення попереднього відрізка.
        if (closed || !alert.handle().swig().eq(handle!!.swig())) return
        val piece = when (alert) {
            is BlockFinishedAlert -> alert.pieceIndex().also { segment.blocks.getOrPut(it, ::BitSet).set(alert.blockIndex()) }
            is PieceFinishedAlert -> alert.pieceIndex().also { segment.verified.putIfAbsent(it, System.nanoTime()) }
            is HashFailedAlert -> alert.pieceIndex().also { segment.blocks -= it }
            is TrackerErrorAlert -> {
                // Власне пояснення трекера корисніше за загальну помилку.
                trackerError = alert.errorMessage().ifBlank { alert.error().message }.trim()
                return
            }
            is TrackerReplyAlert -> {
                trackerError = null
                return
            }
            else -> return
        }
        settle(segment, piece)
        if (piece == position) monitor.notifyAll()
    }

    /**
     * Хеш libtorrent рахує ще до запису на диск. Прочитана в цю мить частина була б
     * із нулями, тому вона вважається наявною лише тоді, коли записано всі її блоки.
     */
    private fun settle(segment: Segment, piece: Int) {
        val verifiedAt = segment.verified[piece] ?: return
        val blocks = (params.torrentInfo.pieceSize(piece) + BLOCK_BYTES - 1) / BLOCK_BYTES
        val written = (segment.blocks[piece]?.cardinality() ?: 0) >= blocks
        // Сповіщення про блоки можуть загубитися, коли їх забагато.
        if (!written && System.nanoTime() - verifiedAt < WRITE_NANOS) return
        segment.have.set(piece)
        segment.verified -= piece
        segment.blocks -= piece
    }

    private fun settle(segment: Segment, status: TorrentStatus) {
        val fresh = piecesOf(status).apply { andNot(segment.have) }
        for (piece in fresh.stream()) {
            segment.verified.putIfAbsent(piece, System.nanoTime())
            settle(segment, piece)
        }
    }

    /** Плеєр читає [piece]: качати її та наступні першими. */
    private fun demand(piece: Int) {
        if (closed) return
        position = piece
        if (directoryWith(piece) != null) return
        if (active?.wanted?.get(piece) != true) start(piece, required = true)
        val segment = active ?: return
        if (!lead.isEmpty) {
            if (!lead[piece]) finishLead(segment, piece)
        } else if (piece < focus || segment.nextMissing(focus) < piece) {
            focusOn(segment, piece)
        }
        // Повторне встановлення відсувало б термін, і частина лишалася б за повільним учасником.
        if (piece == urgentPiece) return
        urgentPiece = piece
        for (i in 0 until deadlinePieces) {
            val next = piece + i
            // Термін вмикає завантаження частини, тож решту до часу не чіпаємо.
            if (!lead.isEmpty && !lead[next]) continue
            if (segment.wanted[next] && !segment.have[next]) handle!!.setPieceDeadline(next, i * 500)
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
        val status = handle?.status()
        val have = BitSet()
        stored.forEach { have.or(it.have) }
        active?.let { have.or(it.have) }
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
            "tracker" to trackerError,
        )
    }

    /** Файл субтитрів цілком або null, якщо він ще качається. */
    @Synchronized
    fun sideFile(index: Int): ByteArray? = side.read(index)

    /** Чи лишилося що качати. Між відрізками на мить буває false. */
    @Synchronized
    fun busy(): Boolean = active?.let { it.nextMissing(it.from) >= 0 } ?: false

    @Synchronized
    fun checkpoint(target: File) {
        if (closed || chunked) return
        val segment = active ?: return
        val have = (segment.have.clone() as BitSet).apply { or(side.have) }
        cache.checkpoint(target, cacheKey, segment.directory, have)
    }

    @Synchronized
    fun close() {
        if (closed) return
        session.removeListener(progress)
        if (!chunked) freeze()
        closed = true
        monitor.notifyAll()
    }

    /** Після зупинки сесії лишає файл у кеші, щоб не качати його знову. */
    fun keep() {
        val segment = stored.singleOrNull()?.takeIf { !chunked } ?: return
        cache.put(cacheKey, segment.directory, segment.have.apply { or(side.have) })
    }

    private fun segmentDirectory() = File(root, "chunk-$counter")

    /** Стежить за чергою завантаження й готує наступний відрізок, щойно поточний докачано. */
    @Synchronized
    private fun tick(): Boolean {
        if (closed) return false
        if (!utpEnabled && System.nanoTime() > utpTime) {
            // Дехто з учасників за NAT доступний лише так.
            enableUtp(true)
        }
        if (reconnectTime?.let { System.nanoTime() > it } == true) reconnectQuickly(false)
        val segment = active
        if (segment != null) {
            settle(segment, handle!!.status(TorrentHandle.QUERY_PIECES))
            side.update(handle!!, segment.directory)
            if (!lead.isEmpty) {
                lead.andNot(segment.have)
                if (!lead.isEmpty && System.nanoTime() < leadDeadline) return true
                finishLead(segment, segment.from)
            }
            if (segment.nextMissing(focus) >= 0) return true
            // Попереду все є: можна повернутися до пропущеного.
            if (segment.nextMissing(segment.from) >= 0) {
                focusOn(segment, segment.from)
                return true
            }
            if (!chunked) return true
        }
        var next = position
        while (next <= lastPiece && directoryWith(next) != null) next++
        if (next <= lastPiece && next < position + 2 * chunkPieces) start(next, required = false)
        return true
    }

    private fun start(from: Int, required: Boolean) {
        val to = minOf(from + chunkPieces - 1, lastPiece)
        val wanted = BitSet()
        for (piece in from..to) if (directoryWith(piece) == null) wanted.set(piece)
        if (from == firstPiece) {
            // У кінці файлу часто лежить індекс контейнера, плеєр просить його одразу.
            for (piece in tailStart..lastPiece) if (directoryWith(piece) == null) wanted.set(piece)
        }
        freeze()
        side.reset()
        if (!makeRoom(wanted.cardinality(), to, required)) return

        val directory = segmentDirectory().apply { mkdirs() }
        counter++
        fileIn(directory).takeIf { !it.exists() }?.let {
            it.parentFile!!.mkdirs()
            createFile(it)
        }
        val cached = resumed
        resumed?.let { have ->
            val bits = bitfield(pieceCount)
            for (piece in have.stream()) bits.set_bit(piece)
            params.swig().set_have_pieces(bits)
            resumed = null
        }
        params.savePath = directory.path
        // Файли з пріоритетом 0 libtorrent пише у службовий .parts.
        params.filePriorities(
            Array(files.numFiles()) { if (it == fileIndex || it in side) Priority.DEFAULT else Priority.IGNORE },
        )
        params.peers(peers)
        if (peers.isNotEmpty()) reconnectQuickly(true)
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
        active = Segment(from, to, wanted, directory).apply { cached?.let { have.or(it) } }
        handle = added
        focus = from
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

    private fun finishLead(segment: Segment, piece: Int) {
        lead.clear()
        urgentPiece = -1
        focusOn(segment, piece)
    }

    /** Качає від [piece] до кінця, а пропущене раніше — згодом. */
    private fun focusOn(segment: Segment, piece: Int) {
        focus = piece
        prioritize(handle!!, (segment.wanted.clone() as BitSet).apply { clear(0, piece) })
    }

    private fun prioritize(target: TorrentHandle, pieces: BitSet) {
        val extra = if (lead.isEmpty) side.wanted() else BitSet()
        target.prioritizePieces(
            Array(pieceCount) {
                when {
                    extra[it] -> Priority.TOP_PRIORITY
                    pieces[it] -> Priority.DEFAULT
                    else -> Priority.IGNORE
                }
            },
        )
    }

    /** Від'єднує поточний відрізок від libtorrent, лишаючи докачане на диску. */
    private fun freeze() {
        val segment = active ?: return
        val current = handle!!
        settle(segment, current.status(TorrentHandle.QUERY_PIECES))
        side.update(current, segment.directory)
        remember(current.peerInfo())
        session.remove(current)
        active = null
        handle = null
        if (segment.have.isEmpty) segment.directory.deleteRecursively() else stored += segment
    }

    /**
     * З відомими учасниками наступний відрізок стартує без нового пошуку.
     *
     * Увімкнений uTP libtorrent пробує першим, і кожен учасник без нього забирав би 4 с на марну
     * спробу. Тож якщо дані йшли переважно через TCP, відрізок знову починається лише з TCP.
     */
    private fun remember(current: List<PeerInfo>) {
        // Порт вхідного з'єднання тимчасовий: за ним учасника не знайти.
        val working = current.filter { it.has(peer_info.local_connection) && !it.has(peer_info.connecting) }
        working.mapNotNull { endpointOf(it.ip()) }.ifEmpty { null }?.let { peers = it }
        val (utp, tcp) = working.partition { it.has(peer_info.utp_socket) }
        if (utpEnabled && tcp.sumOf { it.totalDownload() } > utp.sumOf { it.totalDownload() }) enableUtp(false)
    }

    private fun PeerInfo.has(flag: peer_flags_t) = flags() and flag.to_int() != 0

    private fun enableUtp(enabled: Boolean) {
        session.applySettings(SettingsPack().setBoolean(settings_pack.bool_types.enable_outgoing_utp.swigValue(), enabled))
        utpEnabled = enabled
        utpTime = System.nanoTime() + UTP_DELAY_NANOS
    }

    /**
     * Роздавач міг ще не помітити, що з'єднання попереднього відрізка закрито. Тоді нове він
     * відхиляє як повторне, а libtorrent типово чекає хвилину до наступної спроби.
     * Довго так не лишаємо: недоступних учасників libtorrent після кількох спроб забуває.
     */
    private fun reconnectQuickly(enabled: Boolean) {
        val seconds = if (enabled) 1 else RECONNECT_SECONDS
        session.applySettings(SettingsPack().setInteger(settings_pack.int_types.min_reconnect_time.swigValue(), seconds))
        reconnectTime = if (enabled) System.nanoTime() + RECONNECT_NANOS else null
    }

    /** Звільняє місце для [pieces] частин відрізка, що закінчується на [to]. */
    private fun makeRoom(pieces: Int, to: Int, required: Boolean): Boolean {
        if (!chunked) return true
        while (stored.sumOf { it.have.cardinality() } + pieces > capacityPieces) {
            val removable = stored.filter { it !== tail }
            val victim = removable.filter { it.to < position }.minByOrNull { it.to }
                // Після перемотування назад далекі відрізки не мають заважати ближчим.
                ?: removable.filter { required || it.from > to }.maxByOrNull { it.from }
                ?: return false
            keepTail(victim)
            victim.directory.deleteRecursively()
            stored -= victim
        }
        return true
    }

    /** Перед видаленням [segment] переносить кінець файлу в окрему теку. */
    private fun keepTail(segment: Segment) {
        val pieces = segment.have.get(0, lastPiece + 1).apply { clear(0, tailStart) }
        if (tail != null || pieces.isEmpty) return
        val directory = segmentDirectory()
        counter++
        val copied = runCatching {
            val target = fileIn(directory).apply { parentFile!!.mkdirs() }
            createFile(target)
            RandomAccessFile(fileIn(segment.directory), "r").use { input ->
                RandomAccessFile(target, "rw").use { output ->
                    for (piece in pieces.stream()) {
                        val start = (piece * pieceLength - fileOffset).coerceAtLeast(0)
                        val end = minOf((piece + 1) * pieceLength - fileOffset, fileSize)
                        val buffer = ByteArray((end - start).toInt())
                        input.seek(start)
                        input.readFully(buffer)
                        output.seek(start)
                        output.write(buffer)
                    }
                }
            }
        }.isSuccess
        if (!copied) {
            directory.deleteRecursively()
            return
        }
        tail = Segment(tailStart, lastPiece, pieces, directory).apply { have.or(pieces) }.also { stored += it }
    }

    private fun piecesOf(status: TorrentStatus): BitSet {
        val pieces = status.pieces()
        val result = BitSet()
        for (piece in firstPiece..minOf(lastPiece, pieces.size() - 1)) if (pieces.getBit(piece)) result.set(piece)
        return result
    }

    internal companion object {
        /** Адреса з [PeerInfo.ip]: «tcp://1.2.3.4:51413» або «tcp://[::1]:51413». */
        fun endpointOf(ip: String): TcpEndpoint? = runCatching {
            val address = ip.substringAfter("://")
            TcpEndpoint(address.substringBeforeLast(':').trim('[', ']'), address.substringAfterLast(':').toInt())
        }.getOrNull()

        const val BLOCK_BYTES = 16 * 1024L
        const val MB = 1024L * 1024
        const val STOP_FREE_BYTES = 100 * MB
        const val MIN_CHUNKED_BYTES = 200 * MB
        const val MIN_CHUNKED_PIECES = 8
        const val MAX_CHUNK_BYTES = 1024 * MB
        const val DEADLINE_BYTES = 8 * MB
        const val TAIL_BYTES = 8 * MB
        const val LEAD_BYTES = 1 * MB
        const val UTP_DELAY_NANOS = 10_000_000_000L

        /** Типове значення libtorrent. */
        const val RECONNECT_SECONDS = 60
        const val RECONNECT_NANOS = 6_000_000_000L
        const val WRITE_NANOS = 5_000_000_000L
        const val LEAD_TIMEOUT_NANOS = 10_000_000_000L
    }
}
