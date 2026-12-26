package app.gamenative.wow.casc

import app.gamenative.wow.casc.LocalStorage.HEADER_SIZE
import app.gamenative.wow.casc.LocalStorage.KEY_BYTES
import java.io.Closeable
import java.io.File
import java.io.FileOutputStream
import java.io.IOException
import java.io.RandomAccessFile
import java.nio.ByteBuffer
import java.nio.file.Files
import java.nio.file.StandardCopyOption
import java.security.MessageDigest
import java.util.TreeMap

/**
 * The storage the game itself reads and streams into, `Data/data`: what it holds, and how a finished download is added
 * to it. The game's own segments are never written to, so what it already has needs neither a second download nor a
 * second copy.
 */
class GameStorage(val dir: File) {
    /** What index [bucket] lists now. Empty without a readable one, or when the game replaces it meanwhile. */
    fun entries(bucket: Int): List<LocalStorage.Entry> = try {
        read(bucket)
    } catch (_: IOException) {
        emptyList()
    }

    private fun read(bucket: Int): List<LocalStorage.Entry> =
        indexes().filter { it.bucket == bucket }.sortedByDescending { it.version }
            .firstNotNullOfOrNull { LocalStorage.readCurrent(it.file.readBytes(), bucket) }.orEmpty()

    /** Whether no index lists anything. Fails rather than guess when one can't be read: the caller replaces an empty storage. */
    fun isEmpty() = (0 until LocalStorage.BUCKETS).all { read(it).isEmpty() }

    fun segment(number: Int) = StorageBuilder.segmentFile(dir, number)

    /**
     * Moves the segments of [staging], a [StorageBuilder]'s folder, in beside the game's own and writes indexes that list
     * both. A file in both is taken from [staging]. The game must be closed. [staging] is left for the caller to delete;
     * until then another call finishes one that was cut short, see [isAdding].
     */
    fun add(staging: File) {
        val movesFile = File(staging, MOVES)
        val resumed = movesFile.isFile
        val moves = TreeMap<Int, Int>()
        if (resumed) {
            movesFile.forEachLine { line -> line.split(" ").let { (from, to) -> moves[from.toInt()] = to.toInt() } }
        }

        val records = StorageBuilder.readJournal(staging)
        val staged = sortedSetOf<Int>()
        records.forEach { _, segment, _, _ -> staged += segment }
        val waiting = staged.filter { StorageBuilder.segmentFile(staging, it).isFile }
        var next = maxOf(highestSegment(), moves.values.maxOrNull() ?: -1) + 1
        // The game may have run since and made a segment under a number that was meant for one of ours.
        for (from in waiting) if (moves[from]?.let { !segment(it).exists() } != true) moves[from] = next++
        if (next > LocalStorage.MAX_SEGMENTS) throw IOException("Game storage is full")
        replace(movesFile, moves.entries.joinToString("") { "${it.key} ${it.value}\n" }.toByteArray())

        dir.mkdirs()
        // The game's notes on free space and on what it used last. They don't know the new files, and it makes them anew.
        dir.listFiles { f -> f.name == "shmem" || f.name.endsWith(".lru") }.orEmpty().forEach { it.delete() }
        for (from in waiting) {
            val to = segment(moves.getValue(from))
            Files.move(StorageBuilder.segmentFile(staging, from).toPath(), to.toPath(), StandardCopyOption.ATOMIC_MOVE)
        }

        val old = indexes()
        val version = (old.maxOfOrNull { it.version } ?: 0) + 1
        SegmentReaders(dir).use { readers ->
            // One bucket at a time keeps only a sixteenth of the entries in memory.
            for (b in 0 until LocalStorage.BUCKETS) {
                val added = HashMap<ByteBuffer, LocalStorage.Entry?>()
                records.forEach { key, from, offset, size ->
                    if (LocalStorage.bucket(key) != b) return@forEach
                    val short = key.copyOf(KEY_BYTES)
                    val segment = moves[from]
                    // After a cut-short run the game may have run, and it could reuse space no index listed yet.
                    val good = segment != null && (!resumed || readers.holds(segment, key, offset, size))
                    if (added[ByteBuffer.wrap(short)] == null) {
                        added[ByteBuffer.wrap(short)] = if (good) LocalStorage.Entry(short, segment!!, offset, size) else null
                    }
                }
                val kept = read(b).filter {
                    ByteBuffer.wrap(it.key) !in added && (!it.reserved || readers.holds(it.segment, it.key, it.offset, it.size))
                }
                LocalStorage.writeIndex(File(dir, LocalStorage.indexFileName(b, version)), b, kept + added.values.filterNotNull())
            }
        }
        // Only now: until every new index is there, the old ones still describe the game's own files.
        old.forEach { it.file.delete() }
    }

    private class Index(val file: File, val bucket: Int, val version: Int)

    private fun indexes(): List<Index> = names().mapNotNull { name ->
        INDEX_NAME.matchEntire(name)?.destructured?.let { (bucket, version) ->
            Index(File(dir, name), bucket.toInt(16), version.toLong(16).toInt())
        }
    }

    /** Fails when the folder is there but can't be listed: taken for empty, its files would be replaced or written over. */
    private fun names(): Array<String> = dir.list() ?: if (dir.exists()) throw IOException("Couldn't list $dir") else emptyArray()

    private fun highestSegment() =
        names().mapNotNull { SEGMENT_NAME.matchEntire(it)?.groupValues?.get(1)?.toInt() }.maxOrNull() ?: -1

    companion object {
        /** In the staging folder while [add] runs: where each of its segments goes. */
        const val MOVES = "moves.txt"

        private val INDEX_NAME = Regex("([0-9a-f]{2})([0-9a-f]{8})\\.idx")
        private val SEGMENT_NAME = Regex("data\\.(\\d{3,4})")

        /** Whether an [add] of [staging] was cut short. Nothing else may use the folder before it is finished. */
        fun isAdding(staging: File) = File(staging, MOVES).isFile

        private fun replace(file: File, bytes: ByteArray) {
            val temp = File(file.parentFile, "${file.name}.new")
            FileOutputStream(temp).use { out ->
                out.write(bytes)
                out.fd.sync()
            }
            Files.move(temp.toPath(), file.toPath(), StandardCopyOption.ATOMIC_MOVE)
        }
    }
}

/** A [SegmentReader] per segment asked for, for checks here and there. */
private class SegmentReaders(private val dir: File) : Closeable {
    private val open = HashMap<Int, SegmentReader?>()

    fun holds(segment: Int, key: ByteArray, offset: Long, size: Int): Boolean =
        open.getOrPut(segment) { runCatching { SegmentReader(StorageBuilder.segmentFile(dir, segment), 64 * 1024) }.getOrNull() }
            ?.holds(key, offset, size) ?: false

    override fun close() = open.values.forEach { it?.close() }
}

/** Checks files in one segment against their keys. Fastest front to back: it reads ahead by [bufferSize]. */
class SegmentReader(file: File, bufferSize: Int = 1024 * 1024) : Closeable {
    private val input = RandomAccessFile(file, "r")
    private val length = input.length()
    private val buffer = ByteArray(bufferSize)
    private var start = 0L
    private var filled = 0
    private val digest = MessageDigest.getInstance("MD5")

    /**
     * Whether the entry at [offset], [size] bytes with its header, is the file of [key] (or of a key that starts with it)
     * and undamaged. The key covers only the header of a file in chunks, so each chunk is checked against its own hash.
     */
    fun holds(key: ByteArray, offset: Long, size: Int): Boolean = try {
        check(key, offset, size)
    } catch (_: IOException) {
        false
    }

    private fun check(key: ByteArray, offset: Long, size: Int): Boolean {
        val end = offset + size
        if (offset < 0 || size < HEADER_SIZE + 8 || end > length) return false
        val header = bytes(offset, HEADER_SIZE)
        // The game leaves the key's last seven bytes empty here, so only the data can vouch for those.
        if ((0 until KEY_BYTES).any { key[it] != header[15 - it] }) return false
        if (Integer.reverseBytes(ByteBuffer.wrap(header).getInt(16)) != size) return false

        val blte = offset + HEADER_SIZE
        val intro = ByteBuffer.wrap(bytes(blte, 8))
        if (intro.getInt(0) != BLTE_MAGIC) return false
        val tableSize = intro.getInt(4)
        if (tableSize == 0) return md5(blte, end - blte).startsWith(key)
        if (tableSize < 12 || tableSize > end - blte) return false

        if (!md5(blte, tableSize.toLong()).startsWith(key)) return false
        val table = ByteBuffer.wrap(bytes(blte, tableSize))
        val chunks = table.getInt(8) and 0xFFFFFF
        // 24 bytes a chunk: both sizes and the hash. A newer form adds a hash of the decoded data.
        val row = if (chunks > 0) (tableSize - 12) / chunks else 0
        if ((row != 24 && row != 40) || 12 + row * chunks != tableSize) return false
        var position = blte + tableSize
        val expected = ByteArray(16)
        for (i in 0 until chunks) {
            val at = 12 + i * row
            val chunk = table.getInt(at)
            if (chunk < 0 || chunk > end - position) return false
            table.position(at + 8)
            table.get(expected)
            if (!md5(position, chunk.toLong()).contentEquals(expected)) return false
            position += chunk
        }
        return position == end
    }

    private fun ByteArray.startsWith(key: ByteArray) = key.indices.all { this[it] == key[it] }

    private fun md5(from: Long, count: Long): ByteArray {
        read(from, count) { at, n -> digest.update(buffer, at, n) }
        return digest.digest()
    }

    private fun bytes(from: Long, count: Int): ByteArray {
        val out = ByteArray(count)
        var done = 0
        read(from, count.toLong()) { at, n ->
            System.arraycopy(buffer, at, out, done, n)
            done += n
        }
        return out
    }

    /** Hands [count] bytes from [from] on to [use], as places in [buffer]. */
    private inline fun read(from: Long, count: Long, use: (Int, Int) -> Unit) {
        var position = from
        var left = count
        while (left > 0) {
            if (position < start || position >= start + filled) {
                input.seek(position)
                start = position
                filled = 0
                val n = input.read(buffer)
                if (n <= 0) {
                    digest.reset()
                    throw IOException("Segment ended early")
                }
                filled = n
            }
            val at = (position - start).toInt()
            val n = minOf(left, (filled - at).toLong()).toInt()
            use(at, n)
            position += n
            left -= n
        }
    }

    override fun close() = input.close()

    private companion object {
        const val BLTE_MAGIC = 0x424C5445
    }
}
