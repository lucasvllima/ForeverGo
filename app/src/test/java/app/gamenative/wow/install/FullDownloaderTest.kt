package app.gamenative.wow.install

import app.gamenative.wow.casc.GameStorage
import app.gamenative.wow.casc.LocalStorage
import app.gamenative.wow.casc.StorageBuilder
import app.gamenative.wow.product.BuildInfo
import app.gamenative.wow.product.WowProduct
import app.gamenative.wow.tact.TactFixtures
import app.gamenative.wow.tact.TactFixtures.DownloadSpec
import app.gamenative.wow.tact.hex
import java.io.File
import java.io.RandomAccessFile
import java.io.IOException
import java.nio.file.Files
import java.util.concurrent.CopyOnWriteArrayList
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import okhttp3.OkHttpClient
import okhttp3.mockwebserver.Dispatcher
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import okhttp3.mockwebserver.RecordedRequest
import okio.Buffer
import org.junit.After
import org.junit.Assert.assertArrayEquals
import app.gamenative.R
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test

class FullDownloaderTest {
    private val server = MockWebServer()
    private val requested = CopyOnWriteArrayList<String>()
    private val files = mutableMapOf<String, ByteArray>()
    private var failPath: String? = null
    private lateinit var root: File

    private val archive1 = "a1".repeat(16)
    private val archive2 = "a2".repeat(16)
    private val downloadEkey = "dd".repeat(16)

    /** Files by name: the BLTE bytes and their key. */
    private val blte = mutableMapOf<String, Pair<String, ByteArray>>()
    private lateinit var buildKey: String

    private fun file(name: String, seed: Int, chunked: Boolean = true): Pair<String, ByteArray> {
        val bytes = if (chunked) {
            TactFixtures.blte(listOf(ByteArray(2000) { (it * seed).toByte() }, ByteArray(700) { seed.toByte() }), 'Z')
        } else {
            TactFixtures.blte(listOf(ByteArray(900) { (seed + it).toByte() }), 'N', headerless = true)
        }
        val keyed = if (chunked) bytes.copyOf(12 + 24 * 2) else bytes
        return (TactFixtures.md5(keyed) to bytes).also { blte[name] = it }
    }

    private fun cdnPath(kind: String, key: String) = "/tpr/wow/$kind/${key.substring(0, 2)}/${key.substring(2, 4)}/$key"

    @Before
    fun setUp() {
        root = Files.createTempDirectory("full").toFile()
        val near1 = file("near1", 3)
        val near2 = file("near2", 5, chunked = false)
        val far = file("far", 7)
        val other = file("other", 11)
        val loose = file("loose", 13)
        val german = file("german", 17)
        val missing = "ee".repeat(16)

        // near1 and near2 sit close together and share a request; far is past the merge gap and gets its own.
        val a1 = ByteArray(200_000)
        val spots = mapOf("near1" to 100, "near2" to 100 + near1.second.size + 50, "german" to 20_000, "far" to 150_000)
        spots.forEach { (name, at) -> blte.getValue(name).second.copyInto(a1, at) }
        files[cdnPath("data", archive1)] = a1
        files[cdnPath("data", "$archive1.index")] =
            TactFixtures.archiveIndex(spots.entries.associate { (name, at) -> blte.getValue(name).let { (key, bytes) -> key to (at to bytes.size) } })
        val a2 = ByteArray(10) + other.second
        files[cdnPath("data", archive2)] = a2
        files[cdnPath("data", "$archive2.index")] = TactFixtures.archiveIndex(mapOf(other.first to (10 to other.second.size)))
        files[cdnPath("data", loose.first)] = loose.second

        val us = setOf("Windows", "arm64", "enUS", "US")
        val manifest = TactFixtures.downloadManifest(
            listOf(
                DownloadSpec(near1.first, near1.second.size.toLong(), us),
                DownloadSpec(near2.first, near2.second.size.toLong(), us),
                DownloadSpec(far.first, far.second.size.toLong(), us),
                DownloadSpec(other.first, other.second.size.toLong(), us),
                DownloadSpec(loose.first, loose.second.size.toLong(), us),
                DownloadSpec(german.first, german.second.size.toLong(), setOf("Windows", "arm64", "deDE", "US", "EU")),
                DownloadSpec(missing, 1234, us),
            ),
            version = 2,
        )
        files[cdnPath("data", downloadEkey)] = TactFixtures.blte(listOf(manifest), 'Z')
        val buildConfig = "# Build Configuration\ndownload = ${"00".repeat(16)} $downloadEkey\n"
        val cdnConfig = "# CDN Configuration\narchives = $archive1 $archive2\n"
        buildKey = TactFixtures.md5(buildConfig.toByteArray())
        val cdnKey = TactFixtures.md5(cdnConfig.toByteArray())
        files[cdnPath("config", buildKey)] = buildConfig.toByteArray()
        files[cdnPath("config", cdnKey)] = cdnConfig.toByteArray()

        server.dispatcher = object : Dispatcher() {
            override fun dispatch(request: RecordedRequest): MockResponse {
                val path = request.path!!
                requested += path
                if (path == failPath) return MockResponse().setResponseCode(500)
                val body = files[path] ?: return MockResponse().setResponseCode(404)
                val range = request.getHeader("Range")?.removePrefix("bytes=")?.split("-")?.map { it.toInt() }
                val slice = if (range != null) body.copyOfRange(range[0], minOf(range[1] + 1, body.size)) else body
                return MockResponse().setResponseCode(if (range != null) 206 else 200).setBody(Buffer().write(slice))
            }
        }
        server.start()

        writeBuildInfo("enUS", cdnKey)
    }

    private fun writeBuildInfo(
        locale: String,
        cdnKey: String = BuildInfo.read(root)!!.active(WowProduct.FOREVER)!!.getValue("CDN Key"),
        branch: String = "us",
    ) {
        val info = BuildInfo(
            GameInstaller.BUILD_INFO_HEADER,
            listOf(
                mapOf(
                    "Branch" to branch, "Active" to "1", "Build Key" to buildKey, "CDN Key" to cdnKey, "CDN Path" to "tpr/wow",
                    "CDN Hosts" to "${server.hostName}:${server.port}",
                    "Tags" to "Windows arm64 US? $locale speech?:Windows arm64 US? $locale text?",
                    "Version" to "1.60.1.70707", "Product" to WowProduct.FOREVER.code,
                ),
            ),
        )
        File(root, BuildInfo.FILE_NAME).writeText(info.serialize())
    }

    @After
    fun tearDown() = server.shutdown()

    private fun downloader(space: Long = Long.MAX_VALUE, gameRunning: () -> Boolean = { false }) =
        FullDownloader(http = OkHttpClient(), cdnScheme = "http", workers = 2, usableSpace = { space }, gameRunning = gameRunning, retryDelayMs = { 0 }, gamePollMs = 10)

    private val req get() = InstallRequest(root, WowProduct.FOREVER, full = true)

    /** Every key in the game's storage at [version], with the bytes stored behind its header. */
    private fun stored(version: Int): Map<String, ByteArray> {
        val dir = File(root, "Data/data")
        return (0 until 16).flatMap { b ->
            LocalStorage.readIndex(File(dir, LocalStorage.indexFileName(b, version)).readBytes(), b)!!
        }.associate { entry ->
            val data = File(dir, "data.%03d".format(entry.segment)).readBytes()
            val start = entry.offset.toInt()
            val header = data.copyOfRange(start, start + 30)
            hex(header.copyOf(16).reversedArray()).substring(0, 18) to data.copyOfRange(start + 30, start + entry.size)
        }
    }

    @Test
    fun downloadsTheSelectionIntoTheGamesStorage() = runBlocking {
        val live = File(root, "Data/data").apply { mkdirs() }
        File(live, "0000000004.idx").writeText("old")
        File(live, "shmem").writeText("old")

        val progress = CopyOnWriteArrayList<InstallProgress>()
        downloader().run(req) { progress += it }

        val keys = stored(5)
        for (name in listOf("near1", "near2", "far", "other", "loose")) {
            val (key, bytes) = blte.getValue(name)
            assertArrayEquals(name, bytes, keys[key.substring(0, 18)])
        }
        assertEquals("only the US selection, without the file the CDN doesn't have", 5, keys.size)
        assertFalse("the old storage is replaced whole", File(live, "shmem").exists())
        assertFalse(File(root, "Data/${FullDownloader.STAGING}").exists())
        assertFalse(File(live, StorageBuilder.JOURNAL).exists())
        assertTrue(FullDownloader.isComplete(root, WowProduct.FOREVER))
        assertEquals(InstallProgress.Phase.DONE, progress.last().phase)
        // near1 and near2 came in one ranged request, far in another.
        assertEquals(2, requested.count { it == cdnPath("data", archive1) })
    }

    @Test
    fun resumesWithoutFetchingWhatIsAlreadyStored() = runBlocking {
        failPath = cdnPath("data", archive2)
        try {
            downloader().run(req) {}
            throw AssertionError("expected failure")
        } catch (_: IOException) {
        }
        assertFalse(FullDownloader.isComplete(root, WowProduct.FOREVER))
        assertNull("the game's storage is untouched until the end", File(root, "Data/data").list())
        assertTrue(File(root, "Data/${FullDownloader.STAGING}/${StorageBuilder.JOURNAL}").length() > 0)

        failPath = null
        requested.clear()
        downloader().run(req) {}
        assertFalse(requested.contains(cdnPath("data", archive1)))
        assertTrue(requested.contains(cdnPath("data", archive2)))
        assertEquals(5, stored(1).size)
    }

    @Test
    fun languagesWithoutATagGetEnglishInsteadOfEveryLanguage() = runBlocking {
        for (locale in listOf("enGB", "itIT")) {
            File(root, "Data/data").deleteRecursively()
            writeBuildInfo(locale)
            val before = File(root, BuildInfo.FILE_NAME).readText()
            downloader().run(req) {}
            val keys = stored(1)
            assertEquals(locale, 5, keys.size)
            assertFalse(locale, blte.getValue("german").first.substring(0, 18) in keys)
            assertEquals("the install stays in the player's language", before, File(root, BuildInfo.FILE_NAME).readText())
            assertTrue(locale, FullDownloader.isComplete(root, WowProduct.FOREVER))
        }
    }

    @Test
    fun resumesADownloadThatHoldsOtherLanguagesToo() = runBlocking {
        writeBuildInfo("enGB")
        val staged = StorageBuilder(File(root, "Data/${FullDownloader.STAGING}"))
        staged.openSegment().use { segment ->
            for (name in listOf("german", "near1")) {
                val (key, bytes) = blte.getValue(name)
                assertTrue(segment.append(TactFixtures.unhex(key), bytes.size, bytes.inputStream()))
            }
        }
        staged.commit()
        val near1 = blte.getValue("near1").second.size.toLong()
        val total = listOf("near1", "near2", "far", "other", "loose").sumOf { blte.getValue(it).second.size.toLong() } + 1234

        try {
            downloader(space = 0).run(req) {}
            throw AssertionError("expected failure")
        } catch (e: InsufficientSpaceException) {
            assertEquals("only the rest of the selection needs space", ((total - near1) * 1.05).toLong() + 1_000_000_000, e.needed)
        }

        val progress = CopyOnWriteArrayList<InstallProgress>()
        downloader().run(req) { progress += it }
        val downloading = progress.filter { it.phase == InstallProgress.Phase.DOWNLOADING }
        assertEquals(near1, downloading.first().doneBytes)
        assertTrue(progress.all { it.doneBytes <= it.totalBytes })
        assertEquals(total to total, downloading.last().let { it.doneBytes to it.totalBytes })
        assertEquals(listOf<Any>(6, 6), downloading.last().detail!!.args.toList())

        val keys = stored(1)
        assertEquals("the five selected files and the German one already there", 6, keys.size)
        for ((key, bytes) in blte.values) assertArrayEquals(bytes, keys[key.substring(0, 18)])
        assertTrue(FullDownloader.isComplete(root, WowProduct.FOREVER))
    }

    @Test
    fun aFileThatFailsItsCheckIsNotLeftOutAsDone() = runBlocking {
        val (key, bytes) = blte.getValue("loose")
        files[cdnPath("data", key)] = bytes.copyOf().apply { this[30] = (this[30] + 1).toByte() }
        try {
            downloader().run(req) {}
            throw AssertionError("expected failure")
        } catch (_: IOException) {
        }
        assertFalse(FullDownloader.isComplete(root, WowProduct.FOREVER))
        assertNull("the game's storage is untouched until the end", File(root, "Data/data").list())

        // Try again in Settings: only the file that failed is fetched.
        files[cdnPath("data", key)] = bytes
        requested.clear()
        downloader().run(req) {}
        assertTrue(requested.contains(cdnPath("data", key)))
        assertFalse(requested.any { it == cdnPath("data", archive1) || it == cdnPath("data", archive2) })
        assertArrayEquals(bytes, stored(1)[key.substring(0, 18)])
        assertTrue(FullDownloader.isComplete(root, WowProduct.FOREVER))
    }

    @Test
    fun anArchiveTheCdnLostIsNotLeftOutAsDone() = runBlocking {
        val archive = files.remove(cdnPath("data", archive2))!!
        try {
            downloader().run(req) {}
            throw AssertionError("expected failure")
        } catch (_: IOException) {
        }
        assertFalse(FullDownloader.isComplete(root, WowProduct.FOREVER))

        files[cdnPath("data", archive2)] = archive
        downloader().run(req) {}
        assertEquals(5, stored(1).size)
        assertTrue(FullDownloader.isComplete(root, WowProduct.FOREVER))
    }

    @Test
    fun anotherLanguageOrRegionIsNotComplete() = runBlocking {
        downloader().run(req) {}
        assertTrue(FullDownloader.isComplete(root, WowProduct.FOREVER))
        writeBuildInfo("deDE")
        assertFalse("language", FullDownloader.isComplete(root, WowProduct.FOREVER))
        writeBuildInfo("enUS", branch = "eu")
        assertFalse("region", FullDownloader.isComplete(root, WowProduct.FOREVER))
        writeBuildInfo("enUS")
        assertTrue(FullDownloader.isComplete(root, WowProduct.FOREVER))
    }

    @Test
    fun ordersArchiveFilesPastTwoMillionPositions() {
        val spots = listOf(0xFFFFFFFFL to 2_105_684, 4097L to 0, 4096L to 2_097_152, 0L to Int.MAX_VALUE)
        val order = spots.map { (offset, position) -> FullDownloader.packSpot(offset, position) }.sorted().map(FullDownloader::spotPosition)
        assertEquals(listOf(Int.MAX_VALUE, 2_097_152, 0, 2_105_684), order)
    }

    @Test
    fun waitsForTheGameToCloseBeforeSwapping() = runBlocking {
        var checks = 0
        val details = CopyOnWriteArrayList<Int?>()
        downloader(gameRunning = { checks++ < 3 }).run(req) { details += it.detail?.text }
        assertTrue(details.contains(R.string.fw_dl_waiting))
        assertEquals(5, stored(1).size)
    }

    /** Puts [names] in the game's own storage as version 4, as the game would have streamed them. */
    private fun gameHas(vararg names: String): File {
        val live = File(root, "Data/data")
        val builder = StorageBuilder(live)
        builder.openSegment().use { segment ->
            for (name in names) {
                val (key, bytes) = blte.getValue(name)
                assertTrue(segment.append(TactFixtures.unhex(key), bytes.size, bytes.inputStream()))
            }
        }
        builder.finish(4)
        File(live, StorageBuilder.JOURNAL).delete()
        // The game stores only the first nine bytes of a key, in reverse, and leaves the rest empty.
        RandomAccessFile(File(live, "data.000"), "rw").use { file ->
            var at = 0L
            for (name in names) {
                file.seek(at)
                file.write(ByteArray(7))
                at += LocalStorage.HEADER_SIZE + blte.getValue(name).second.size
            }
        }
        File(live, "shmem").writeText("the game's own bookkeeping")
        return live
    }

    private fun archiveRequests(): List<String> {
        val loose = blte.getValue("loose").first
        return requested.filter { !it.endsWith(".index") && (archive1 in it || archive2 in it || loose in it) }
    }

    private fun assertHasEverything(version: Int) {
        val keys = stored(version)
        for (name in listOf("near1", "near2", "far", "other", "loose")) {
            val (key, bytes) = blte.getValue(name)
            assertArrayEquals(name, bytes, keys[key.substring(0, 18)])
        }
        assertTrue(FullDownloader.isComplete(root, WowProduct.FOREVER))
        assertFalse(File(root, "Data/${FullDownloader.STAGING}").exists())
    }

    @Test
    fun aGameThatHasEverythingIsLeftAsItIs() = runBlocking {
        val live = gameHas("near1", "near2", "far", "other", "loose")
        val before = live.listFiles()!!.associate { it.name to hex(it.readBytes()) }

        // Nothing is moved, so the game may stay open.
        withTimeout(10_000) { downloader(gameRunning = { true }).run(req) {} }

        assertEquals("nothing is downloaded again", emptyList<String>(), archiveRequests())
        assertEquals(before, live.listFiles()!!.associate { it.name to hex(it.readBytes()) })
        assertHasEverything(4)
    }

    @Test
    fun onlyWhatTheGameLacksIsDownloadedAndAdded() = runBlocking {
        val live = gameHas("near1", "far", "loose", "german")
        val before = File(live, "data.000").readBytes()

        val progress = CopyOnWriteArrayList<InstallProgress>()
        downloader().run(req) { progress += it }

        assertEquals("near2 and other, one request each", 2, archiveRequests().size)
        assertHasEverything(5)
        assertArrayEquals("the game's own data stays in place", before, File(live, "data.000").readBytes())
        assertTrue("what the selection doesn't cover stays too", blte.getValue("german").first.substring(0, 18) in stored(5))
        assertFalse("the game makes its bookkeeping anew", File(live, "shmem").exists())
        assertFalse("no index of the old version is left", File(live, LocalStorage.indexFileName(0, 4)).exists())
        assertTrue(progress.all { it.doneBytes <= it.totalBytes })
    }

    @Test
    fun onlyWhatTheGameLacksNeedsSpace() = runBlocking {
        gameHas("near1", "near2", "far", "loose")
        try {
            downloader(space = 0).run(req) {}
            throw AssertionError("expected failure")
        } catch (e: InsufficientSpaceException) {
            val rest = blte.getValue("other").second.size + 1234L
            assertEquals((rest * 1.05).toLong() + 1_000_000_000, e.needed)
        }
    }

    @Test
    fun aDamagedFileInTheGamesStorageIsDownloadedAgain() = runBlocking {
        val live = gameHas("near1", "near2", "far", "other", "loose")
        // The last byte is in the last file's last chunk, which its key alone doesn't cover.
        RandomAccessFile(File(live, "data.000"), "rw").use {
            it.seek(it.length() - 1)
            val last = it.read()
            it.seek(it.length() - 1)
            it.write(last xor 1)
        }
        downloader().run(req) {}
        assertEquals(listOf(cdnPath("data", blte.getValue("loose").first)), archiveRequests())
        assertHasEverything(5)
    }

    @Test
    fun aDownloadStartedOverWhatTheGameHasIsGivenBack() = runBlocking {
        // What an older app left behind: it fetched everything anew.
        val live = gameHas("near1", "near2", "far", "other", "loose")
        val staged = StorageBuilder(File(root, "Data/${FullDownloader.STAGING}"))
        staged.openSegment().use { segment ->
            for (name in listOf("near1", "far")) {
                val (key, bytes) = blte.getValue(name)
                assertTrue(segment.append(TactFixtures.unhex(key), bytes.size, bytes.inputStream()))
            }
        }
        staged.commit()

        downloader().run(req) {}
        assertEquals(emptyList<String>(), archiveRequests())
        assertHasEverything(4)
        assertFalse("no second copy is added", File(live, "data.001").exists())
    }

    @Test
    fun anAdditionTheAppDiedInIsFinished() = runBlocking {
        val live = gameHas("near1", "far")
        val staging = File(root, "Data/${FullDownloader.STAGING}")
        val staged = StorageBuilder(staging)
        for (name in listOf("near2", "other")) {
            val (key, bytes) = blte.getValue(name)
            // A segment each: the size asked for leaves no room for a second file.
            staged.openSegment(LocalStorage.SEGMENT_SIZE - 30).use {
                assertTrue(it.append(TactFixtures.unhex(key), bytes.size, bytes.inputStream()))
            }
        }
        staged.commit()
        // Killed after the first segment was moved, before any index was written. The game then ran and made a segment of its own.
        File(staging, GameStorage.MOVES).writeText("0 1\n1 2\n")
        assertTrue(File(staging, "data.000").renameTo(File(live, "data.001")))
        File(live, "data.002").writeText("the game's")

        downloader().run(req) {}
        assertEquals("only the loose file was missing", listOf(cdnPath("data", blte.getValue("loose").first)), archiveRequests())
        assertEquals("the game's", File(live, "data.002").readText())
        assertHasEverything(6)
    }

    @Test
    fun aStorageThatCannotBeListedIsNotTakenForEmpty() {
        // A plain file stands in for a folder the system fails to list: it is there, and listing it gives null.
        val live = GameStorage(File(root, "unlistable").apply { writeText("") })
        assertThrows(IOException::class.java) { live.isEmpty() }
        assertThrows(IOException::class.java) { live.add(File(root, "staged").apply { mkdirs() }) }
        assertTrue(GameStorage(File(root, "missing")).isEmpty())
    }

    @Test
    fun aStorageThatLosesItsIndexesMeanwhileKeepsItsSegments() = runBlocking {
        val live = gameHas("near1", "far")
        val before = File(live, "data.000").readBytes()
        var polls = 0
        val losesIndexes = { live.listFiles { f -> f.name.endsWith(".idx") }!!.forEach { it.delete() }; polls++ == 0 }
        try {
            downloader(gameRunning = losesIndexes).run(req) {}
            throw AssertionError("expected failure")
        } catch (_: IOException) {
        }
        assertArrayEquals("the game's data is still there", before, File(live, "data.000").readBytes())
    }

    @Test
    fun refusesWithoutAnInstall() = runBlocking {
        File(root, BuildInfo.FILE_NAME).delete()
        try {
            downloader().run(req) {}
            throw AssertionError("expected failure")
        } catch (e: IOException) {
            assertTrue(e.message!!.contains("Install"))
        }
    }
}
