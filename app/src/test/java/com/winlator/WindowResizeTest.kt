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
    private val windows = WindowManager(ScreenInfo("1466x628"), drawables)
    private val game = windows.createWindow(
        7, windows.rootWindow, 0, 0, 1466, 628, WindowAttributes.WindowClass.INPUT_OUTPUT, visual, visual.depth, null,
    )
    private val replaced = mutableListOf<Drawable>()

    init {
        windows.addOnWindowModificationListener(object : WindowManager.OnWindowModificationListener {
            override fun onReplaceWindowContent(window: Window, oldContent: Drawable) {
                assertSame(game, window)
                assertNotSame(oldContent, window.content)
                replaced += oldContent
            }
        })
    }

    private fun configure(mask: Int, vararg values: Int) {
        val stream = mockk<XInputStream> { every { readInt() } returnsMany values.toList() }
        windows.configureWindow(game, Bitmask(mask.toLong()), stream)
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
}
