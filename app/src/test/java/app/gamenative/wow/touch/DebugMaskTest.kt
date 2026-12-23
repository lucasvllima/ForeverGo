package app.gamenative.wow.touch

import android.app.Activity
import android.graphics.Color
import android.graphics.drawable.ColorDrawable
import android.os.Looper
import android.view.View
import android.view.ViewGroup
import android.widget.FrameLayout
import androidx.core.view.children
import app.gamenative.wow.debug.DebugStrip
import app.gamenative.wow.debug.DebugTimeline
import com.winlator.renderer.XServerRenderer
import com.winlator.xserver.ScreenInfo
import com.winlator.xserver.XServer
import io.mockk.every
import io.mockk.mockk
import org.junit.After
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf

/** The black mask over the addon's strip: it grows with Debug Log at once, and stays on the game when that has bars around it. */
@RunWith(RobolectricTestRunner::class)
class DebugMaskTest {
    @After
    fun tearDown() {
        DebugTimeline.on = false
    }

    @Test
    fun maskFollowsDebugLogDuringAGame() {
        val activity = Robolectric.buildActivity(Activity::class.java).setup().get()
        val host = FrameLayout(activity).also(activity::setContentView)
        val xServer = mockk<XServer>(relaxed = true)
        val screen = ScreenInfo("1414x652")
        XServer::class.java.getField("screenInfo").apply { isAccessible = true }.set(xServer, screen)
        XServer::class.java.getField("windowManager").apply { isAccessible = true }.set(xServer, mockk<com.winlator.xserver.WindowManager>(relaxed = true))
        every { xServer.renderer.isFullscreen } returns true
        WowTouchLayer.attach(host, xServer, mockk(relaxed = true), {}, {}, {}, {})
        shadowOf(Looper.getMainLooper()).idle()
        val layer = WowTouchLayer.root as ViewGroup
        val mask = layer.children.first { (it.background as? ColorDrawable)?.color == Color.BLACK }
        fun covers(columns: Int, rows: Int) = mask.width >= columns * 4 * layer.width / 1414 && mask.height >= rows * 4 * layer.height / 652

        assertTrue(layer.width > 0 && covers(BeaconCodec.CELLS + BeaconV2.CELLS, 1))
        val small = mask.width

        DebugTimeline.on = true
        TouchSession.debug(true)
        shadowOf(Looper.getMainLooper()).idle()
        assertTrue("log strip uncovered", covers(DebugStrip.COLUMNS, 1 + DebugStrip.ROWS) && mask.width > small)

        DebugTimeline.on = false
        TouchSession.debug(false)
        shadowOf(Looper.getMainLooper()).idle()
        assertTrue("small again", mask.width == small)
        host.removeView(layer as View)
    }

    /** A phone unfolded with the game open: bars above and below, and the strip ends where the game does. */
    @Test
    fun maskStaysOnAGameWithBars() {
        val activity = Robolectric.buildActivity(Activity::class.java).setup().get()
        val host = FrameLayout(activity)
        val xServer = mockk<XServer>(relaxed = true)
        XServer::class.java.getField("screenInfo").apply { isAccessible = true }.set(xServer, ScreenInfo("1466x628"))
        XServer::class.java.getField("windowManager").apply { isAccessible = true }.set(xServer, mockk<com.winlator.xserver.WindowManager>(relaxed = true))
        val renderer = mockk<XServerRenderer>(relaxed = true)
        every { xServer.renderer } returns renderer
        every { renderer.isLetterboxed } returns true
        WowTouchLayer.attach(host, xServer, mockk(relaxed = true), {}, {}, {}, {})
        shadowOf(Looper.getMainLooper()).idle()
        val layer = WowTouchLayer.root as ViewGroup
        val mask = layer.children.first { (it.background as? ColorDrawable)?.color == Color.BLACK }
        fun place(w: Int, h: Int) {
            layer.measure(View.MeasureSpec.makeMeasureSpec(w, View.MeasureSpec.EXACTLY), View.MeasureSpec.makeMeasureSpec(h, View.MeasureSpec.EXACTLY))
            layer.layout(0, 0, w, h)
        }

        // Measured on a Galaxy Z Fold: the strip's pixels were rows 1447 to 1451 of 1968.
        place(2184, 1968)
        assertTrue("strip uncovered: ${mask.top}..${mask.bottom}", mask.top <= 1446 && mask.bottom >= 1452)
        assertTrue("covers the game: ${mask.top}", mask.top >= 1440)

        // Bars at the sides.
        place(2520, 600)
        val left = (2520 - 1466 * 600 / 628) / 2
        assertTrue("${mask.left}", mask.left in left - 2..left && mask.bottom == 600)

        // Stretched over the screen: no bars.
        every { renderer.isLetterboxed } returns false
        layer.requestLayout()
        place(2184, 1968)
        assertTrue("${mask.left} ${mask.bottom}", mask.left == 0 && mask.bottom == 1968)
        host.removeView(layer as View)
    }
}
