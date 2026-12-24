package io.github.otantalum.toloka_client

import org.libtorrent4j.FileStorage
import org.libtorrent4j.TorrentHandle
import java.io.File
import java.util.BitSet

/**
 * Малі файли поруч із відео (субтитри). Качаються разом із ним, але не
 * заважають старту: [PieceStore] додає їхні частини, коли плеєр уже має початок.
 */
class SideFiles(private val files: FileStorage, private val indexes: List<Int>) {
    private val pieceLength = files.pieceLength().toLong()
    private val ready = HashMap<Int, ByteArray>()

    /** Наявні частини цих файлів у поточній теці. */
    val have = BitSet()

    operator fun contains(fileIndex: Int) = fileIndex in indexes

    /** null — ще не докачано. */
    fun read(fileIndex: Int): ByteArray? = ready[fileIndex]

    /** Частини файлів, яких ще немає. */
    fun wanted() = BitSet().apply { waiting().forEach { or(piecesOf(it)) } }

    /** Забирає докачані файли з [directory]. */
    fun update(handle: TorrentHandle, directory: File) {
        for (index in waiting()) {
            val pieces = piecesOf(index)
            for (piece in pieces.stream()) if (handle.havePiece(piece)) have.set(piece)
            pieces.andNot(have)
            if (!pieces.isEmpty) continue
            ready[index] = runCatching { File(files.filePath(index, directory.path)).readBytes() }.getOrNull() ?: continue
        }
    }

    /** Нова тека ще порожня. */
    fun reset() = have.clear()

    private fun waiting() = indexes.filter { it !in ready }

    private fun piecesOf(index: Int): BitSet {
        val offset = files.fileOffset(index)
        val size = files.fileSize(index)
        val pieces = BitSet()
        if (size > 0) pieces.set((offset / pieceLength).toInt(), ((offset + size - 1) / pieceLength).toInt() + 1)
        return pieces
    }
}
