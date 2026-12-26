package app.gamenative.wow.ui

import android.app.Application
import androidx.activity.ComponentActivity
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.test.core.app.ApplicationProvider
import app.gamenative.PrefManager
import app.gamenative.wow.ui.components.Links
import app.gamenative.wow.ui.theme.ForeverGoTheme
import kotlinx.coroutines.test.TestScope
import org.junit.Assert.assertEquals
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config

/** A test build is never offered an update, so it must not call itself up to date. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], qualifiers = "w832dp-h384dp-land-xhdpi", shadows = [AllFilesAccess::class])
class VersionCardTest {
    @get:Rule
    val rule = createAndroidComposeRule<ComponentActivity>()
    private lateinit var launcher: LauncherController

    @Before
    fun setUp() {
        PrefManager.init(ApplicationProvider.getApplicationContext())
        launcher = LauncherController(rule.activity, TestScope()) {}
        launcher.appUpdateChecked = true
    }

    private fun show(testBuild: Boolean) = rule.setContent { ForeverGoTheme { VersionCard(launcher, testBuild) } }

    @Test
    fun aTestBuildSaysSoAndLeadsToTheReleases() {
        show(testBuild = true)
        rule.onNodeWithText("Up to date", substring = true).assertDoesNotExist()
        rule.onNodeWithText("Test build, no updates", substring = true).assertIsDisplayed()

        rule.onNodeWithText("Get release").performClick()
        assertEquals("${Links.REPO}/releases/latest", shadowOf(rule.activity.application as Application).nextStartedActivity.dataString)
    }

    @Test
    fun aReleaseStaysUpToDate() {
        show(testBuild = false)
        rule.onNodeWithText("Up to date", substring = true).assertIsDisplayed()
        rule.onNodeWithText("Check for updates").assertIsDisplayed()
    }
}
