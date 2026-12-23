package app.gamenative.wow.touch

import android.app.Application
import android.view.View
import android.view.ViewGroup
import android.widget.FrameLayout
import androidx.core.view.children
import com.winlator.xserver.ScreenInfo
import com.winlator.xserver.XServer
import io.mockk.mockk
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(application = Application::class, sdk = [34])
class WowTouchLayerEditTest {
    @Test fun jumpStepsAsideInEditMode() {
        assertTrue(WowTouchLayer.shown("key:JUMP", SessionMode.TOUCH, BeaconState(0), padVoice = false))
        assertFalse(WowTouchLayer.shown("key:JUMP", SessionMode.TOUCH, BeaconState(1 shl 4), padVoice = false))
    }

    @Test fun voiceButtonFollowsItsSwitchWhileTheGameRuns() {
        val app = RuntimeEnvironment.getApplication()
        TouchSettings.set(app, TouchOption.MIC, false)
        val xServer = mockk<XServer>(relaxed = true)
        XServer::class.java.getField("screenInfo").apply { isAccessible = true }.set(xServer, ScreenInfo(1280, 720))
        XServer::class.java.getField("windowManager").apply { isAccessible = true }.set(xServer, mockk<com.winlator.xserver.WindowManager>(relaxed = true))
        try {
            WowTouchLayer.attach(FrameLayout(app), xServer, mockk(relaxed = true), {}, {}, {}, {})
            val voice = (WowTouchLayer.root as ViewGroup).children.single { it is VoiceTalkButton }
            TouchSession.onBeacon(1)
            assertEquals("off", View.GONE, voice.visibility)

            TouchSettings.set(app, TouchOption.MIC, true)
            TouchSession.refresh()
            assertEquals("on", View.VISIBLE, voice.visibility)

            TouchSettings.set(app, TouchOption.MIC, false)
            TouchSession.refresh()
            assertEquals("off again", View.GONE, voice.visibility)
        } finally {
            TouchSession.detach()
            BeaconReader.disarm()
        }
    }
}
