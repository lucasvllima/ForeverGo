package com.winlator

import com.winlator.xconnector.XInputStream
import com.winlator.xserver.Bitmask
import com.winlator.xserver.Drawable
import com.winlator.xserver.DrawableManager
import com.winlator.xserver.PixmapManager
import com.winlator.xserver.ScreenInfo
import com.winlator.xserver.Window
import com.winlator.xserver.WindowAttributes
import com.winlator.xserver.WindowManager
import com.winlator.xserver.XServer
import io.mockk.every
import io.mockk.mockk
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotSame
import org.junit.Assert.assertSame
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.Implementation
import org.robolectric.annotation.Implements

@RunWith(RobolectricTestRunner::class)
@Config(shadows = [WindowResizeTest.DrawableWithoutNative::class], instrumentedPackages = ["com.winlator.xserver.Drawable"])
class WindowResizeTest {
    /** Drawable loads the native library, which a host test doesn't have. */
    @Implements(Drawable::class)
    class DrawableWithoutNative {
        companion object {
            @JvmStatic
            @Implementation
            fun __staticInitializer__() = Unit
        }
    }

    private val xServer = mockk<XServer>(relaxed = true).also {
        XServer::class.java.getField("pixmapManager").apply { isAccessible = true }.set(it, PixmapManager())
    }
    private val drawables = DrawableManager(xServer)
    private val visual = drawables.visual
    private val screen = ScreenInfo("1466x628")
    private val windows = WindowManager(screen, drawables)
    private val desktop = windows.createWindow(5, windows.rootWindow, 0, 0, 1466, 628, WindowAttributes.WindowClass.INPUT_OUTPUT, visual, visual.depth, null)
    private val game = windows.createWindow(
        7, desktop, 0, 0, 1466, 628, WindowAttributes.WindowClass.INPUT_OUTPUT, visual, visual.depth, null,
    )
    private val replaced = mutableListOf<Drawable>()
    private val screens = mutableListOf<Pair<Int, Int>>()

    init {
        windows.addOnWindowModificationListener(object : WindowManager.OnWindowModificationListener {
            override fun onReplaceWindowContent(window: Window, oldContent: Drawable) {
                assertNotSame(oldContent, window.content)
                if (window === game) replaced += oldContent
            }

            override fun onScreenResized(width: Int, height: Int) {
                screens += width to height
            }
        })
    }

    private fun configure(mask: Int, vararg values: Int, window: Window = game) {
        val stream = mockk<XInputStream> { every { readInt() } returnsMany values.toList() }
        windows.configureWindow(window, Bitmask(mask.toLong()), stream)
    }

    @Test
    fun everyResizeHandsOverTheOldSurface() {
        val before = mutableListOf<Drawable>()
        for (i in 0 until 60) {
            before += game.content
            configure(Window.FLAG_WIDTH or Window.FLAG_HEIGHT, if (i % 2 == 0) 1012 else 1466, if (i % 2 == 0) 912 else 628)
        }
        assertEquals(before, replaced)
    }

    @Test
    fun aMoveOrTheSameSizeKeepsTheSurface() {
        val content = game.content
        configure(Window.FLAG_X or Window.FLAG_Y, 10, 20)
        configure(Window.FLAG_WIDTH or Window.FLAG_HEIGHT, 1466, 628)
        assertSame(content, game.content)
        assertEquals(emptyList<Drawable>(), replaced)
    }

    @Test
    fun theScreenFollowsTheGameAndWinesDesktopStays() {
        windows.setScreenFollowsGame(true)
        configure(Window.FLAG_WIDTH or Window.FLAG_HEIGHT, 1012, 912)
        configure(Window.FLAG_WIDTH or Window.FLAG_HEIGHT, 1466, 628)
        configure(Window.FLAG_WIDTH or Window.FLAG_HEIGHT, 1012, 912)
        assertEquals(listOf(1012 to 912, 1466 to 628, 1012 to 912), screens)
        assertEquals("1012x912", screen.toString())
        val root = windows.rootWindow
        assertEquals(listOf(1466, 628), listOf(root.width.toInt(), root.height.toInt()))
        assertEquals(listOf(1466, 628), listOf(root.content.width.toInt(), root.content.height.toInt()))
    }

    @Test
    fun aPhoneThatDoesNotFoldKeepsItsScreen() {
        configure(Window.FLAG_WIDTH or Window.FLAG_HEIGHT, 1012, 912)
        assertEquals(emptyList<Pair<Int, Int>>(), screens)
        assertEquals("1466x628", screen.toString())
    }

    @Test
    fun otherWindowsLeaveTheScreenAlone() {
        windows.setScreenFollowsGame(true)
        val io = WindowAttributes.WindowClass.INPUT_OUTPUT
        val small = windows.createWindow(8, desktop, 0, 0, 400, 300, io, visual, visual.depth, null)
        val inside = windows.createWindow(9, game, 0, 0, 1466, 628, io, visual, visual.depth, null)
        configure(Window.FLAG_WIDTH or Window.FLAG_HEIGHT, 500, 300, window = small)
        assertEquals(emptyList<Pair<Int, Int>>(), screens)
        configure(Window.FLAG_WIDTH or Window.FLAG_HEIGHT, 1012, 912, window = inside)
        configure(Window.FLAG_WIDTH or Window.FLAG_HEIGHT, 1012, 912, window = desktop)
        assertEquals(emptyList<Pair<Int, Int>>(), screens)
        assertEquals("1466x628", screen.toString())
    }
}
