package com.winlator.xenvironment

import androidx.test.core.app.ApplicationProvider
import java.io.File
import java.nio.file.Files
import java.nio.file.Paths
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

@RunWith(RobolectricTestRunner::class)
class ImageFsTest {
    private val context = ApplicationProvider.getApplicationContext<android.content.Context>()
    private val sharedDir = File(context.filesDir, "imagefs_shared")

    @get:Rule
    val tmp = TemporaryFolder()

    private fun imageFs(): ImageFs = ImageFs.find(tmp.root)
    private fun configDir(): File = File(tmp.root, ".winlator")

    @After
    fun tearDown() {
        sharedDir.deleteRecursively()
    }

    // ── shared dir ────────────────────────────────────────────────────────────

    @Test
    fun getImageFsSharedDir_createsAndReturnsSharedDirectory() {
        val actual = ImageFs.getImageFsSharedDir(context)
        val expected = File(context.filesDir, "imagefs_shared")

        assertTrue("Shared dir should exist after call", actual.exists())
        assertTrue("Shared dir should be a directory", actual.isDirectory)
        assertEquals(expected.absolutePath, actual.absolutePath)
    }

    @Test
    fun getSharedProtonDir_createsAndReturnsSharedProtonDirectory() {
        val actual = ImageFs.getSharedProtonDir(context)
        val expected = File(context.filesDir, "imagefs_shared/proton")

        assertTrue("Shared proton dir should exist after call", actual.exists())
        assertTrue("Shared proton dir should be a directory", actual.isDirectory)
        assertEquals(expected.absolutePath, actual.absolutePath)
    }

    @Test
    fun getSharedProtonDir_isUnderSharedRoot() {
        val sharedRoot = ImageFs.getImageFsSharedDir(context)
        val sharedProton = ImageFs.getSharedProtonDir(context)
        val expected = File(sharedRoot, "proton")

        assertEquals(expected.absolutePath, sharedProton.absolutePath)
    }

    // ── getVariant ────────────────────────────────────────────────────────────

    @Test
    fun `getVariant returns empty string when file is absent`() {
        assertEquals("", imageFs().variant)
    }

    @Test
    fun `getVariant returns empty string when file exists but is empty`() {
        configDir().also { it.mkdirs() }
        File(configDir(), ".variant").createNewFile()

        assertEquals("", imageFs().variant)
    }

    @Test
    fun `getVariant returns empty string when file contains only whitespace`() {
        configDir().also { it.mkdirs() }
        File(configDir(), ".variant").writeText("   ")

        assertEquals("", imageFs().variant)
    }

    @Test
    fun `getVariant returns stored value`() {
        imageFs().createVariantFile("glibc")
        assertEquals("glibc", imageFs().variant)
    }

    // ── getVersion ────────────────────────────────────────────────────────────

    @Test
    fun `getVersion returns 0 when file is absent`() {
        assertEquals(0, imageFs().version)
    }

    @Test
    fun `getVersion returns 0 when file exists but is empty`() {
        configDir().also { it.mkdirs() }
        File(configDir(), ".img_version").createNewFile()

        assertEquals(0, imageFs().version)
    }

    @Test
    fun `getVersion returns 0 when file contains only whitespace`() {
        configDir().also { it.mkdirs() }
        File(configDir(), ".img_version").writeText("   ")

        assertEquals(0, imageFs().version)
    }

    @Test
    fun `getVersion returns 0 when file contains non-numeric content`() {
        configDir().also { it.mkdirs() }
        File(configDir(), ".img_version").writeText("corrupted")

        assertEquals(0, imageFs().version)
    }

    @Test
    fun `getVersion returns stored value`() {
        imageFs().createImgVersionFile(26)
        assertEquals(26, imageFs().version)
    }

    // ── clearTmpDir ───────────────────────────────────────────────────────────

    @Test
    fun `clearTmpDir removes the lock file of an earlier Wine through the tmp link`() {
        val wineTmp = tmp.newFolder("usr", "tmp")
        Files.createSymbolicLink(File(tmp.root, "tmp").toPath(), Paths.get("usr/tmp"))
        File(wineTmp, "ntsync_userspace.v10.shm").writeText("locked")
        File(wineTmp, ".X11-unix").mkdirs()

        assertEquals(emptyList<String>(), imageFs().clearTmpDir())
        assertEquals(emptyList<String>(), wineTmp.list()!!.toList())
        assertTrue(Files.isSymbolicLink(File(tmp.root, "tmp").toPath()))
    }

    @Test
    fun `clearTmpDir follows no other link`() {
        val outside = tmp.newFolder("outside")
        val file = File(outside, "file.txt").apply { writeText("keep") }
        val root = tmp.newFolder("imagefs")
        val link = File(root, "tmp").toPath()
        val home = File(root, "home/file.txt").apply { parentFile!!.mkdirs(); writeText("keep") }

        listOf(outside, home.parentFile!!).forEach {
            Files.createSymbolicLink(link, it.toPath())
            assertEquals(1, ImageFs.find(root).clearTmpDir().size)
            Files.delete(link)
        }

        val wineTmp = File(root, "usr/tmp").apply { mkdirs() }
        Files.createSymbolicLink(link, Paths.get("usr/tmp"))
        Files.createSymbolicLink(File(wineTmp, "link").toPath(), outside.toPath())
        assertEquals(emptyList<String>(), ImageFs.find(root).clearTmpDir())

        assertEquals(emptyList<String>(), wineTmp.list()!!.toList())
        assertEquals(listOf("keep", "keep"), listOf(file, home).map { it.readText() })
    }

    @Test
    fun `the launch empties the temp folder after old Wine is gone and before the sockets`() {
        val source = listOf("src", "app/src").map { File(it, "main/java/app/gamenative/ui/screen/xserver/XServerScreen.kt") }.first { it.isFile }
        val setup = source.readText().substringAfter("private fun setupXEnvironment(")
        val order = listOf("hardKillStaleWineProcesses()", "clearTmpDir()", "UnixSocketConfig.createSocket(").map(setup::indexOf)

        assertTrue("$order", order.first() >= 0)
        assertEquals(order.sorted().distinct(), order)
    }
}
