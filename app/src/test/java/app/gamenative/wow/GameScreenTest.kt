package app.gamenative.wow

import android.os.Looper
import com.winlator.WindowResizeTest
import com.winlator.xconnector.XInputStream
import com.winlator.xserver.Bitmask
import com.winlator.xserver.DrawableManager
import com.winlator.xserver.PixmapManager
import com.winlator.xserver.ScreenInfo
import com.winlator.xserver.Window
import com.winlator.xserver.WindowAttributes
import com.winlator.xserver.WindowManager
import com.winlator.xserver.XServer
import io.mockk.every
import io.mockk.mockk
import java.time.Duration
import org.junit.Assert.assertEquals
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config

/** A Galaxy Z Fold with real X windows and, in place of Wine, a program that sizes the game's window at once. */
@RunWith(RobolectricTestRunner::class)
@Config(shadows = [WindowResizeTest.DrawableWithoutNative::class], instrumentedPackages = ["com.winlator.xserver.Drawable"])
class GameScreenTest {
    private val xServer = mockk<XServer>(relaxed = true).also { set(it, "pixmapManager", PixmapManager()) }
    private val drawables = DrawableManager(xServer)
    private val screen = ScreenInfo("1518x960")
    private val windows = WindowManager(screen, drawables)
    private val asked = mutableListOf<Pair<String, Int>>()
    private var game: Window? = null
    private var waiting: String? = null

    private val gameScreen: GameScreen

    init {
        set(xServer, "screenInfo", screen)
        set(xServer, "windowManager", windows)
        windows.setScreenFollowsGame(true)
        gameScreen = GameScreen(RuntimeEnvironment.getApplication(), xServer, "1466x628", { it.run() }) { size, wait ->
            asked += size to wait
            if (wait > 0) waiting = size else resize(size)
        }
        windows.addOnWindowModificationListener(gameScreen)
    }

    private fun set(server: XServer, field: String, value: Any) = XServer::class.java.getField(field).apply { isAccessible = true }.set(server, value)

    private fun window(id: Int, parent: Window, width: Int, height: Int) =
        windows.createWindow(id, parent, 0, 0, width.toShort(), height.toShort(), WindowAttributes.WindowClass.INPUT_OUTPUT, drawables.visual, drawables.visual.depth, null)

    private fun resize(size: String) {
        val stream = mockk<XInputStream> { every { readInt() } returnsMany size.split("x").map { it.toInt() } }
        windows.configureWindow(game!!, Bitmask((Window.FLAG_WIDTH or Window.FLAG_HEIGHT).toLong()), stream)
    }

    private fun pass(seconds: Long) = shadowOf(Looper.getMainLooper()).idleFor(Duration.ofSeconds(seconds))

    /** The client sizes its window before it shows it, and the waiting program can come in between. */
    private fun launch() {
        gameScreen.onSurface(2520, 1080)
        val desktop = window(5, windows.rootWindow, 1518, 960).also { windows.mapWindow(it) }
        pass(10)
        assertEquals("the program is there before the game", listOf("1466x628" to 120), asked)
        game = window(7, desktop, 1518, 960)
    }

    @Test
    fun aGameThatStartedInTheRightSizeStillFollowsAFold() {
        launch()
        resize(waiting!!)
        windows.mapWindow(game!!)
        pass(10)
        assertEquals("nothing left to do after the start", 1, asked.size)
        gameScreen.onSurface(2184, 1968)
        pass(2)
        assertEquals("1010x910", screen.toString())
        gameScreen.onSurface(2520, 1080)
        pass(2)
        assertEquals("1466x628", screen.toString())
        assertEquals(listOf("1466x628" to 120, "1010x910" to 0, "1466x628" to 0), asked)
    }

    @Test
    fun aWaitingProgramThatCameToNothingIsMadeUpFor() {
        launch()
        windows.mapWindow(game!!)
        resize("1526x972")
        pass(10)
        assertEquals("asked again", "1466x628" to 0, asked[1])
    }

    @Test
    fun foldedWhileTheGameStarts() {
        launch()
        gameScreen.onSurface(2184, 1968)
        resize(waiting!!)
        windows.mapWindow(game!!)
        pass(10)
        assertEquals("1010x910", screen.toString())
    }
}
