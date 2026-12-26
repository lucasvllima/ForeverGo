package app.gamenative.ui.components

import android.app.Application
import androidx.activity.ComponentActivity
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithText
import app.gamenative.R
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(application = Application::class, sdk = [34], qualifiers = "w832dp-h384dp-land-xhdpi")
class BootingSplashTest {
    @get:Rule
    val rule = createAndroidComposeRule<ComponentActivity>()

    @Test
    fun aLongStartSaysWhyAndTheNextOneStartsOver() {
        var launching by mutableStateOf(false)
        // The progress bar never rests.
        rule.mainClock.autoAdvance = false
        rule.setContent { BootingSplash(text = "Launching", launching = launching) }
        val hint = rule.onNodeWithText(rule.activity.getString(R.string.fw_slow_first_start))

        rule.mainClock.advanceTimeBy(SLOW_START_MS * 2)
        hint.assertDoesNotExist()

        launching = true
        rule.mainClock.advanceTimeBy(SLOW_START_MS - 2_000)
        hint.assertDoesNotExist()
        rule.mainClock.advanceTimeBy(4_000)
        hint.assertExists()

        launching = false
        rule.mainClock.advanceTimeBy(1_000)
        hint.assertDoesNotExist()
    }
}
