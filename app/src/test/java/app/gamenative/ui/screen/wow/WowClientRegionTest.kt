package app.gamenative.ui.screen.wow

import android.content.Context
import androidx.test.core.app.ApplicationProvider
import app.gamenative.wow.install.GameInstaller
import app.gamenative.wow.product.BuildInfo
import app.gamenative.wow.product.GameRegions
import app.gamenative.wow.product.WowProduct
import app.gamenative.wow.tact.Cdn
import app.gamenative.wow.tact.TactFixtures
import app.gamenative.wow.tact.TactFixtures.FileSpec
import java.io.File
import java.util.concurrent.CopyOnWriteArrayList
import okhttp3.OkHttpClient
import okhttp3.mockwebserver.Dispatcher
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import okhttp3.mockwebserver.RecordedRequest
import okio.Buffer
import org.junit.After
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

/** The missing-exe download, on a build with a China client and a client for everyone else under one name, as Blizzard ships it. */
@RunWith(RobolectricTestRunner::class)
class WowClientRegionTest {
    @get:Rule
    val folder = TemporaryFolder()

    private val server = MockWebServer()
    private val requested = CopyOnWriteArrayList<String>()
    private val files = mutableMapOf<String, ByteArray>()
    private val china = ByteArray(4000) { 1 }
    private val global = ByteArray(3000) { 2 }
    private val chinaKey = "a1".repeat(16)
    private val globalKey = "b2".repeat(16)
    private val installKey = "c3".repeat(16)
    private val encodingKey = "d4".repeat(16)
    private val exe get() = File(folder.root, "_forever_/Wow-ARM64.exe")

    @Before
    fun setUp() {
        val shared = setOf("Windows", "arm64", "enUS")
        val manifest = TactFixtures.installManifest(
            listOf(FileSpec("Wow-ARM64.exe", china, shared + "CN"), FileSpec("Wow-ARM64.exe", global, shared + setOf("EU", "KR", "TW", "US"))),
        )
        files[installKey] = TactFixtures.blte(listOf(manifest), 'Z')
        files[encodingKey] = TactFixtures.blte(
            listOf(TactFixtures.encodingFile(mapOf(TactFixtures.md5(china) to chinaKey, TactFixtures.md5(global) to globalKey))),
        )
        files[chinaKey] = TactFixtures.blte(listOf(china))
        files[globalKey] = TactFixtures.blte(listOf(global))
        server.dispatcher = object : Dispatcher() {
            override fun dispatch(request: RecordedRequest): MockResponse {
                val key = request.path!!.substringAfterLast('/')
                requested += key
                val body = files[key] ?: return MockResponse().setResponseCode(404)
                val range = request.getHeader("Range")?.removePrefix("bytes=")?.split("-")?.map { it.toInt() }
                val slice = if (range != null) body.copyOfRange(range[0], minOf(range[1] + 1, body.size)) else body
                return MockResponse().setResponseCode(if (range != null) 206 else 200).setBody(Buffer().write(slice))
            }
        }
        server.start()
    }

    @After
    fun tearDown() {
        GameRegions.chosen = null
        server.shutdown()
    }

    private fun download(branch: String) {
        val row = mapOf("Branch" to branch, "Active" to "1", "Tags" to "Windows arm64 enUS", "Product" to "wowf")
        File(folder.root, BuildInfo.FILE_NAME).writeText(BuildInfo(GameInstaller.BUILD_INFO_HEADER, listOf(row)).serialize())
        WowClientDownloader.syncClient(
            context = ApplicationProvider.getApplicationContext<Context>(),
            gameRoot = folder.root,
            product = WowProduct.FOREVER,
            cdn = Cdn(listOf("${server.hostName}:${server.port}"), "tpr/wow", OkHttpClient(), "http"),
            buildConfig = mapOf("install" to listOf("", installKey), "encoding" to listOf("", encodingKey)),
            archives = lazy { null },
            onProgress = { _, _ -> },
        )
    }

    @Test
    fun fetchesOnlyTheRegionsClient() {
        download("eu")
        assertArrayEquals(global, exe.readBytes())
        assertEquals(1, requested.count { it == globalKey })
        assertFalse("China client fetched", chinaKey in requested)
    }

    @Test
    fun aChinaFolderGetsOnlyTheChinaClient() {
        download("cn")
        assertArrayEquals(china, exe.readBytes())
        assertFalse("global client fetched", globalKey in requested)
    }

    @Test
    fun aRegionTheBuildDoesNotListGetsTheGlobalClient() {
        download("sg")
        assertArrayEquals(global, exe.readBytes())
        assertFalse("China client fetched", chinaKey in requested)
    }

    @Test
    fun aFailedDownloadLeavesNoClientBehind() {
        files.remove(globalKey)
        assertTrue(runCatching { download("us") }.isFailure)
        assertFalse(exe.exists())
    }

    @Test
    fun theRightClientOnDiskIsNotFetchedAgain() {
        exe.apply { parentFile!!.mkdirs() }.writeBytes(global)
        download("us")
        assertArrayEquals(global, exe.readBytes())
        assertTrue(requested.none { it == chinaKey || it == globalKey })
    }
}
