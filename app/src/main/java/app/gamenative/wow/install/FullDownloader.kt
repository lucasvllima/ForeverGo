package app.gamenative.wow.install

import app.gamenative.R
import app.gamenative.utils.Net
import app.gamenative.wow.casc.GameStorage
import app.gamenative.wow.casc.LocalStorage
import app.gamenative.wow.casc.SegmentReader
import app.gamenative.wow.casc.StorageBuilder
import app.gamenative.wow.product.BuildInfo
import app.gamenative.wow.product.WowProduct
import app.gamenative.wow.tact.Blte
import app.gamenative.wow.tact.Cdn
import app.gamenative.wow.tact.DownloadManifest
import app.gamenative.wow.tact.TactConfig
import app.gamenative.wow.tact.hex
import com.winlator.core.FileUtils
import java.io.EOFException
import java.io.File
import java.io.IOException
import java.io.InputStream
import java.nio.ByteBuffer
import java.util.BitSet
import java.util.concurrent.ConcurrentLinkedQueue
import java.util.concurrent.atomic.AtomicInteger
import java.util.concurrent.atomic.AtomicLong
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.isActive
import kotlinx.coroutines.job
import kotlinx.coroutines.joinAll
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import okhttp3.OkHttpClient
import timber.log.Timber

/**
 * Downloads everything the game would otherwise stream while it runs, about 50 GB for WoW Forever, straight
 * into the game's own storage. The files come from Blizzard's CDN archives in ranged requests, several at
 * once, into a separate folder. What the game already has in `Data/data` is checked and left where it is; only the rest is
 * fetched, and added to it once complete, so the game keeps working (and can even be played) until then. Interrupted runs
 * resume from the builder's journal.
 */
class FullDownloader(
    private val http: OkHttpClient = Net.http,
    private val cdnScheme: String = "https",
    private val workers: Int = 4,
    private val usableSpace: (File) -> Long = { generateSequence(it) { f -> f.parentFile }.first { f -> f.exists() }.usableSpace },
    /** The game must be closed while its storage is swapped. */
    private val gameRunning: () -> Boolean = { false },
    private val retryDelayMs: (Int) -> Long = { attempt -> minOf(60_000L, 2_000L shl attempt) },
    private val gamePollMs: Long = 5_000,
) {
    suspend fun run(request: InstallRequest, onProgress: (InstallProgress) -> Unit) = withContext(Dispatchers.IO) {
        val req = request.keepingInstallRegion()
        onProgress(InstallProgress(InstallProgress.Phase.RESOLVING, 0, 0, null))
        val data = File(req.root, "Data")
        recoverSwap(data)
        val live = GameStorage(File(data, "data"))
        val staging = File(data, STAGING)
        if (GameStorage.isAdding(staging)) {
            waitForGameToClose(0, onProgress)
            live.add(staging)
            FileUtils.delete(staging)
        }
        val row = BuildInfo.read(req.root)?.active(req.product)?.takeIf { it["Product"] == req.product.code }
            ?: throw IOException("Install ${req.product.displayName} before downloading its game data")
        val buildKey = row.getValue("Build Key")
        val cdn = Cdn(row["CDN Hosts"].orEmpty().split(" ").filter { it.isNotBlank() }, row["CDN Path"].orEmpty(), http, cdnScheme)
        val buildConfig = TactConfig.parse(String(config(req.root, cdn, buildKey)))
        val cdnConfig = TactConfig.parse(String(config(req.root, cdn, row.getValue("CDN Key"))))

        val downloadKey = buildConfig["download"]?.getOrNull(1) ?: throw IOException("This build has no download manifest")
        val manifest = DownloadManifest.parse(Blte.decode(cdn.require("data", downloadKey)))
        val wanted = setOf("Windows", req.arch, manifest.shippedLocale(req.locale), req.region.uppercase())
        val selected = manifest.select(wanted, DownloadManifest.OPTIONAL_TAGS)
        val work = Work(manifest, selected)
        checkLive(work, live, onProgress)
        val reused = work.doneBytes.get()
        // An older app fetched files the game already had. Those copies go.
        val builder = StorageBuilder(staging) { keys, at -> work.find(keys, at).let { it < 0 || !work.isDone(it) } }
        builder.forEachKey { key, offset -> work.find(key, offset).takeIf { it >= 0 }?.let { work.markDone(it) } }
        val previous = work.doneBytes.get()

        if (previous < work.totalBytes) {
            val needed = ((work.totalBytes - previous) * SPACE_MARGIN).toLong() + SPACE_RESERVE
            val available = usableSpace(req.root)
            if (available < needed) throw InsufficientSpaceException(needed, available)
        }

        val archives = cdnConfig["archives"].orEmpty()
        if (previous < work.totalBytes) locate(work, archives, cdn, data, onProgress)
        val queue = ConcurrentLinkedQueue(work.tasks())

        val fetched = AtomicLong()
        cdn.onBytes = { fetched.addAndGet(it) }
        fun report() = onProgress(
            InstallProgress(
                InstallProgress.Phase.DOWNLOADING,
                work.doneBytes.get(),
                work.totalBytes,
                null,
                // Earlier runs' bytes came from the network too, so the time left stays honest after a resume.
                previous - reused + fetched.get(),
                detail = InstallProgress.Step(R.string.fw_dl_data, work.doneCount.get(), work.size),
            ),
        )
        try {
            coroutineScope {
                val ticker = launch {
                    var ticks = 0
                    while (isActive) {
                        report()
                        if (++ticks % COMMIT_TICKS == 0) builder.commit()
                        delay(TICK_MS)
                    }
                }
                List(workers) { launch { worker(queue, work, archives, cdn, builder) } }.joinAll()
                ticker.cancel()
            }
        } finally {
            cdn.onBytes = null
            builder.commit()
        }
        report()
        if (!work.missing.isEmpty) Timber.w("Full download: the CDN has no copy of ${work.missing.cardinality()} files")

        onProgress(InstallProgress(InstallProgress.Phase.FINALIZING, work.totalBytes, work.totalBytes, null, detail = InstallProgress.Step(R.string.fw_dl_writing)))
        val added = builder.count > 0
        if (added) {
            waitForGameToClose(work.totalBytes, onProgress)
            // With anything reused, the download alone is no whole storage and must never replace the game's.
            if (reused == 0L && live.isEmpty()) {
                builder.finish(LocalStorage.highestIndexVersion(live.dir) + 1)
                swap(data)
            } else {
                live.add(staging)
            }
        }
        FileUtils.delete(staging)
        // The game may have run during the download and dropped a file that was counted as there.
        if (added && !hasEverything(work, live)) {
            throw IOException("The game changed its data during the download. Try again to fetch the rest.")
        }
        File(req.root, MARKER).writeText(identity(buildKey, req))
        onProgress(InstallProgress(InstallProgress.Phase.DONE, work.totalBytes, work.totalBytes, null))
    }

    private suspend fun waitForGameToClose(bytes: Long, onProgress: (InstallProgress) -> Unit) {
        while (gameRunning()) {
            val waiting = InstallProgress.Step(R.string.fw_dl_waiting)
            onProgress(InstallProgress(InstallProgress.Phase.FINALIZING, bytes, bytes, null, detail = waiting))
            delay(gamePollMs)
        }
    }

    /** Marks the files the game already has as done, once their data is read and matches. Segments are read side by side. */
    private suspend fun checkLive(work: Work, live: GameStorage, onProgress: (InstallProgress) -> Unit) = coroutineScope {
        val found = work.locateIn(live)
        if (found.segments.isEmpty()) return@coroutineScope
        fun report() = onProgress(InstallProgress(InstallProgress.Phase.DOWNLOADING, work.doneBytes.get(), work.totalBytes, null))
        val ticker = launch {
            while (isActive) {
                report()
                delay(TICK_MS)
            }
        }
        val queue = ConcurrentLinkedQueue(found.segments)
        List(workers) {
            launch {
                while (true) {
                    val (segment, files) = queue.poll() ?: break
                    val opened = runCatching { SegmentReader(live.segment(segment)) }.getOrNull() ?: continue
                    opened.use { reader ->
                        for (spot in files) {
                            ensureActive()
                            val j = spotPosition(spot)
                            if (reader.holds(work.key(j), spotOffset(spot), found.sizes[j])) work.markDone(j)
                        }
                    }
                }
            }
        }.joinAll()
        ticker.cancel()
    }

    private fun hasEverything(work: Work, live: GameStorage): Boolean {
        val seen = work.missing.clone() as BitSet
        for (bucket in 0 until LocalStorage.BUCKETS) {
            for (entry in live.entries(bucket)) work.findStart(entry.key).let { if (it >= 0) seen.set(it) }
        }
        // Two files whose keys start alike share one index entry.
        return (0 until work.size).all { seen[it] || work.findStart(work.key(it)) != it }
    }

    /** Takes tasks until none are left. A failed task goes back on the queue for another worker, a few times. */
    private suspend fun worker(queue: ConcurrentLinkedQueue<Task>, work: Work, archives: List<String>, cdn: Cdn, builder: StorageBuilder) {
        val job = kotlinx.coroutines.currentCoroutineContext().job
        var segment: StorageBuilder.Segment? = null
        fun segmentFor(size: Int): StorageBuilder.Segment {
            segment?.takeIf { it.fits(size.toLong()) }?.let { return it }
            segment?.close()
            return builder.openSegment(size.toLong()).also { segment = it }
        }
        try {
            while (true) {
                job.ensureActive()
                val task = queue.poll() ?: break
                try {
                    run(task, work, archives, cdn, ::segmentFor) { !job.isActive }
                } catch (e: IOException) {
                    val rest = task.entries.copyOfRange(task.finished, task.entries.size)
                    if (task.attempt + 1 >= MAX_ATTEMPTS) throw e
                    Timber.w(e, "Full download: retrying ${rest.size} files")
                    delay(retryDelayMs(task.attempt))
                    queue += Task(task.archive, rest, task.attempt + 1)
                }
            }
        } finally {
            segment?.close()
        }
    }

    /**
     * Streams one task's files into storage: a range of an archive, or a single loose file. [Task.finished]
     * counts the entries dealt with, so after an exception the rest can be tried again.
     */
    private fun run(task: Task, work: Work, archives: List<String>, cdn: Cdn, segmentFor: (Int) -> StorageBuilder.Segment, cancelled: () -> Boolean) {
        val first = task.entries.first()
        if (task.archive < 0) {
            val stream = cdn.open("data", hex(work.key(first)))
            if (stream == null) {
                work.skip(first)
            } else {
                stream.use {
                    val size = if (it.length > 0) it.length.toInt() else work.manifestSize(first).toInt()
                    store(work, first, size, it, segmentFor, cancelled)
                }
            }
            task.finished = 1
            return
        }
        val last = task.entries.last()
        val start = work.offset(first)
        // Its index came from the CDN, so the archive is there: a miss is the CDN's, and the task is tried again.
        val stream = cdn.open("data", archives[task.archive], start until work.offset(last) + work.length(last))
            ?: throw IOException("Blizzard's CDN didn't send archive ${archives[task.archive]}")
        stream.use {
            var position = start
            for (j in task.entries) {
                skipFully(it, work.offset(j) - position)
                store(work, j, work.length(j), it, segmentFor, cancelled)
                position = work.offset(j) + work.length(j)
                task.finished++
            }
        }
    }

    /** Data that doesn't match its key came damaged and is tried again, like a broken connection. */
    private fun store(work: Work, j: Int, size: Int, input: InputStream, segmentFor: (Int) -> StorageBuilder.Segment, cancelled: () -> Boolean) {
        if (!segmentFor(size).append(work.key(j), size, input, cancelled)) throw IOException("A downloaded file was damaged")
        work.markDone(j)
    }

    private fun skipFully(input: InputStream, count: Long) {
        var left = count
        while (left > 0) {
            val n = input.skip(left)
            if (n > 0) {
                left -= n
            } else if (input.read() < 0) {
                throw EOFException("Download ended early")
            } else {
                left--
            }
        }
    }

    /** Finds which archive holds each file still needed, fetching any archive index the install doesn't have yet. */
    private fun locate(work: Work, archives: List<String>, cdn: Cdn, data: File, onProgress: (InstallProgress) -> Unit) {
        val indices = File(data, "indices").apply { mkdirs() }
        archives.forEachIndexed { i, archive ->
            onProgress(
                InstallProgress(InstallProgress.Phase.RESOLVING, 0, 0, null, detail = InstallProgress.Step(R.string.fw_dl_indexes_of, i + 1, archives.size)),
            )
            val file = File(indices, "$archive.index")
            if (!file.isFile || file.length() == 0L) {
                val temp = File(indices, "$archive.index.download")
                if (!cdn.download("data", "$archive.index", temp)) return@forEachIndexed
                temp.renameTo(file)
            }
            val bytes = file.readBytes()
            val buffer = ByteBuffer.wrap(bytes)
            for (block in 0 until bytes.size / INDEX_BLOCK * INDEX_BLOCK step INDEX_BLOCK) {
                var pos = block
                while (pos <= block + INDEX_BLOCK - INDEX_ENTRY) {
                    val j = work.find(bytes, pos)
                    if (j >= 0) work.locate(j, i, buffer.getInt(pos + 20).toLong() and 0xFFFFFFFFL, buffer.getInt(pos + 16))
                    pos += INDEX_ENTRY
                }
            }
        }
    }

    private fun config(root: File, cdn: Cdn, key: String): ByteArray =
        File(root, GameInstaller.configPath(key)).takeIf { it.isFile }?.readBytes() ?: cdn.require("config", key)

    /** Finishes or undoes a swap that a crash interrupted. */
    private fun recoverSwap(data: File) {
        val live = File(data, "data")
        val old = File(data, OLD)
        if (old.exists()) {
            if (live.exists()) FileUtils.delete(old) else old.renameTo(live)
        }
        File(live, StorageBuilder.JOURNAL).takeIf { !File(data, STAGING).exists() }?.delete()
    }

    private fun swap(data: File) {
        val live = File(data, "data")
        val staging = File(data, STAGING)
        val old = File(data, OLD)
        if (live.exists() && !live.renameTo(old)) throw IOException("Couldn't move the old game data aside")
        if (!staging.renameTo(live)) {
            old.renameTo(live)
            throw IOException("Couldn't put the downloaded game data in place")
        }
        File(live, StorageBuilder.JOURNAL).delete()
        FileUtils.delete(old)
    }

    /** One request's worth of files: a run of entries close together in one archive, or a loose file ([archive] -1). */
    private class Task(val archive: Int, val entries: IntArray, val attempt: Int = 0) {
        var finished = 0
    }

    /** Files in the game's storage: each segment's [packSpot]s in order, and every file's size with its header, by position. */
    private class Stored(val segments: List<IndexedValue<LongArray>>, val sizes: IntArray)

    /**
     * The files to download, by position in the selection: key, sizes, where each lives and whether it's done.
     * Keys are found through an open-addressing table on their first 8 bytes.
     */
    private class Work(private val manifest: DownloadManifest, private val selected: IntArray) {
        val size = selected.size
        private val keys = ByteArray(size * 16)
        private val archive = IntArray(size) { -1 }
        private val offsets = LongArray(size)
        private val lengths = IntArray(size)
        private val done = BooleanArray(size)
        private val slots = IntArray(Integer.highestOneBit(maxOf(size, 1)) * 4) { -1 }
        val totalBytes = selected.sumOf { manifest.size(it) }
        val doneBytes = AtomicLong()
        val doneCount = AtomicInteger()
        /** The files the CDN has no copy of. */
        val missing = BitSet()

        init {
            selected.forEachIndexed { j, i ->
                System.arraycopy(manifest.key(i), 0, keys, j * 16, 16)
                var slot = slotOf(keys, j * 16)
                while (slots[slot] >= 0) slot = (slot + 1) and (slots.size - 1)
                slots[slot] = j
            }
        }

        fun key(j: Int) = keys.copyOfRange(j * 16, j * 16 + 16)

        fun manifestSize(j: Int) = manifest.size(selected[j])

        fun offset(j: Int) = offsets[j]

        fun length(j: Int) = lengths[j]

        fun isDone(j: Int) = done[j]

        /** The position of the 16-byte key at [bytes] + [at], or -1 if it isn't wanted. */
        fun find(bytes: ByteArray, at: Int): Int = find(bytes, at, 16)

        /** As [find], for the start of a key as the game's indexes hold it. */
        fun findStart(key: ByteArray): Int = find(key, 0, LocalStorage.KEY_BYTES)

        private fun find(bytes: ByteArray, at: Int, length: Int): Int {
            var slot = slotOf(bytes, at)
            while (true) {
                val j = slots[slot]
                if (j < 0) return -1
                if ((0 until length).all { keys[j * 16 + it] == bytes[at + it] }) return j
                slot = (slot + 1) and (slots.size - 1)
            }
        }

        /** The wanted files [live] lists, by segment and in the order they lie there, with their sizes by position. */
        fun locateIn(live: GameStorage): Stored {
            val segments = IntArray(size) { -1 }
            val places = LongArray(size)
            val sizes = IntArray(size)
            for (bucket in 0 until LocalStorage.BUCKETS) {
                for (entry in live.entries(bucket)) {
                    val j = findStart(entry.key)
                    if (j < 0) continue
                    segments[j] = entry.segment
                    places[j] = entry.offset
                    sizes[j] = entry.size
                }
            }
            val counts = IntArray(LocalStorage.MAX_SEGMENTS)
            segments.forEach { if (it >= 0) counts[it]++ }
            val spots = counts.map { LongArray(it) }
            for (j in 0 until size) if (segments[j] >= 0) spots[segments[j]].let { it[--counts[segments[j]]] = packSpot(places[j], j) }
            return Stored(spots.withIndex().filter { it.value.isNotEmpty() }.onEach { it.value.sort() }, sizes)
        }

        fun locate(j: Int, archiveIndex: Int, offset: Long, length: Int) {
            if (done[j] || archive[j] >= 0) return
            archive[j] = archiveIndex
            offsets[j] = offset
            lengths[j] = length
        }

        @Synchronized
        fun markDone(j: Int) {
            if (done[j]) return
            done[j] = true
            doneBytes.addAndGet(manifestSize(j))
            doneCount.incrementAndGet()
        }

        /** A file the CDN doesn't have counts as handled: the game can't stream it from there either. */
        fun skip(j: Int) {
            synchronized(missing) { missing.set(j) }
            markDone(j)
        }

        /**
         * Archive files grouped into ranged requests: entries in offset order, merged while the gap between
         * them stays under [MERGE_GAP] and the request under [MAX_RANGE]. Files in no archive are fetched loose.
         */
        fun tasks(): List<Task> {
            val tasks = ArrayList<Task>()
            val byArchive = HashMap<Int, MutableList<Long>>()
            for (j in 0 until size) {
                if (done[j]) continue
                if (archive[j] < 0) {
                    tasks += Task(-1, intArrayOf(j))
                } else {
                    byArchive.getOrPut(archive[j]) { ArrayList() } += packSpot(offsets[j], j)
                }
            }
            for ((a, packed) in byArchive) {
                val order = packed.toLongArray().apply { sort() }.map(::spotPosition)
                var run = ArrayList<Int>()
                for (j in order) {
                    val start = run.firstOrNull()?.let { offsets[it] }
                    val end = run.lastOrNull()?.let { offsets[it] + lengths[it] }
                    if (start != null && end != null && (offsets[j] - end > MERGE_GAP || offsets[j] + lengths[j] - start > MAX_RANGE)) {
                        tasks += Task(a, run.toIntArray())
                        run = ArrayList()
                    }
                    run += j
                }
                if (run.isNotEmpty()) tasks += Task(a, run.toIntArray())
            }
            return tasks
        }

        private fun slotOf(bytes: ByteArray, at: Int): Int {
            var h = 0L
            for (i in 0 until 8) h = (h shl 8) or (bytes[at + i].toLong() and 0xFF)
            return ((h xor (h ushr 29)) * -0x61c8864680b583ebL ushr 32).toInt() and (slots.size - 1)
        }
    }

    companion object {
        /** The folder the storage is built in, next to the game's own `Data/data`. */
        const val STAGING = "foreverywhere-download"
        const val OLD = "foreverywhere-replaced"

        /** Holds the build key of the last full download, next to `.build.info`. */
        const val MARKER = ".foreverywhere-full"

        private const val INDEX_BLOCK = 4096
        private const val INDEX_ENTRY = 24
        private const val MERGE_GAP = 64 * 1024L
        private const val MAX_RANGE = 8L * 1024 * 1024
        private const val MAX_ATTEMPTS = 10
        private const val TICK_MS = 500L
        private const val COMMIT_TICKS = 4
        private const val SPACE_MARGIN = 1.05
        private const val SPACE_RESERVE = 1_000_000_000L

        /**
         * An archive offset and a file's position in one long that sorts by offset. Offsets are 32 bits in the archive
         * indexes and a position is never negative, so 31 bits hold any position and the long stays positive.
         */
        internal fun packSpot(offset: Long, position: Int) = (offset shl 31) or position.toLong()

        internal fun spotPosition(spot: Long) = (spot and 0x7FFFFFFF).toInt()

        internal fun spotOffset(spot: Long) = spot ushr 31

        /**
         * Whether everything for the installed build, language and region is downloaded. A game update, or another
         * language or region in Settings, brings new files to stream. A marker of an older app holds the build alone.
         */
        fun isComplete(root: File, product: WowProduct): Boolean {
            val build = BuildInfo.read(root)?.active(product)?.get("Build Key") ?: return false
            val marker = runCatching { File(root, MARKER).readText().trim() }.getOrNull()
            return marker == build || marker == identity(build, InstallRequest(root, product).keepingInstallRegion())
        }

        private fun identity(build: String, req: InstallRequest) = "$build ${req.locale} ${req.region}"
    }
}
