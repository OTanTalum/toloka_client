package io.github.otantalum.toloka_client

import java.io.File
import java.util.BitSet

/**
 * Останній переглянутий файл і перелік його перевірених частин.
 *
 * Лежить у кеші застосунку, тож Android сам видалить його, коли забракне місця.
 */
class VideoCache(private val directory: File) {
    private val data = File(directory, "data")
    private val key = File(directory, "key")
    private val pieces = File(directory, "pieces")

    /** Переносить дані до [target], якщо збережено саме [wanted]. Інші дані видаляє. */
    fun take(wanted: String, target: File): BitSet? {
        val have = runCatching {
            if (key.readText() != wanted) return@runCatching null
            // Система могла видалити сам файл, а перелік лишити.
            if (data.walk().none { it.isFile }) return@runCatching null
            target.parentFile?.mkdirs()
            BitSet.valueOf(pieces.readBytes()).takeIf { data.renameTo(target) }
        }.getOrNull()
        directory.deleteRecursively()
        return have
    }

    fun put(newKey: String, source: File, have: BitSet) {
        directory.deleteRecursively()
        directory.mkdirs()
        if (!source.renameTo(data)) return
        pieces.writeBytes(have.toByteArray())
        // Ключ останнім: без нього неповний запис не використається.
        key.writeText(newKey)
    }
}
