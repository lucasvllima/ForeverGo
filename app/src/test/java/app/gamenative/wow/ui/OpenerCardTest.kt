package app.gamenative.wow.ui

import android.content.Context
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.test.core.app.ApplicationProvider
import app.gamenative.PrefManager
import app.gamenative.ui.component.QuickMenu
import app.gamenative.ui.theme.PluviaTheme
import app.gamenative.wow.touch.Opener
import app.gamenative.wow.touch.Openers
import app.gamenative.wow.touch.TouchSession
import io.mockk.mockk
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

/** The Quick Menu's Controls page changes what opens the keyboard and the Quick Menu. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], qualifiers = "w891dp-h411dp-land-xhdpi")
class OpenerCardTest {
    @get:Rule
    val rule = createComposeRule()
    private val context: Context = ApplicationProvider.getApplicationContext()

    @Before
    fun setUp() {
        PrefManager.init(context)
        context.getSharedPreferences("wow_settings", Context.MODE_PRIVATE).edit().clear().commit()
        // The page opens only while the touch layer runs.
        TouchSession.attach(context, mockk(relaxed = true))
    }

    @After
    fun tearDown() = TouchSession.detach()

    @Test
    fun theQuickMenuPageSwapsATakenTapAndSavesIt() {
        rule.setContent { PluviaTheme { QuickMenu(isVisible = true, onDismiss = {}, onItemSelected = { false }) } }
        rule.onNodeWithText("Controls").performClick()
        rule.onNodeWithText("Open Quick Menu").performScrollTo()

        rule.onAllNodesWithText("4 fingers")[0].performScrollTo().performClick()
        rule.runOnIdle { assertEquals(Openers(Opener.FOUR, Opener.THREE), Openers.load(context)) }

        rule.onAllNodesWithText("Button")[1].performScrollTo().performClick()
        rule.runOnIdle { assertEquals(Openers(Opener.FOUR, Opener.BUTTON), Openers.load(context)) }
    }
}
