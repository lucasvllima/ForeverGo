package app.gamenative.ui.component

import android.content.Context
import androidx.activity.OnBackPressedDispatcher
import androidx.activity.compose.LocalOnBackPressedDispatcherOwner
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.input.InputMode
import androidx.compose.ui.input.InputModeManager
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalInputModeManager
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.SemanticsNodeInteraction
import androidx.compose.ui.test.assertHeightIsAtLeast
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsEnabled
import androidx.compose.ui.test.assertIsFocused
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.assertIsNotFocused
import androidx.compose.ui.test.assertIsNotSelected
import androidx.compose.ui.test.assertIsOff
import androidx.compose.ui.test.assertIsOn
import androidx.compose.ui.test.assertIsSelected
import androidx.compose.ui.test.getUnclippedBoundsInRoot
import androidx.compose.ui.test.hasAnyAncestor
import androidx.compose.ui.test.assert
import androidx.compose.ui.test.hasScrollAction
import androidx.compose.ui.test.hasStateDescription
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performKeyInput
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.test.pressKey
import androidx.compose.ui.test.requestFocus
import androidx.compose.ui.text.TextLayoutResult
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.dp
import androidx.test.core.app.ApplicationProvider
import app.gamenative.PrefManager
import app.gamenative.R
import app.gamenative.events.AndroidEvent
import app.gamenative.PluviaApp
import android.os.SystemClock
import android.view.KeyEvent
import app.gamenative.ui.theme.PluviaTheme
import app.gamenative.ui.util.ScreenEffectsConfig
import app.gamenative.wow.touch.Control
import app.gamenative.wow.touch.TouchOption
import app.gamenative.wow.touch.TouchSession
import app.gamenative.wow.touch.TouchSettings
import app.gamenative.wow.touch.TouchSink
import app.gamenative.wow.touch.UiMode
import app.gamenative.wow.ui.BackPressGuard
import com.winlator.container.Container
import com.winlator.renderer.EffectComposer
import com.winlator.renderer.GLRenderer
import com.winlator.renderer.effects.ToonEffect
import com.winlator.widget.XServerViewGL
import com.winlator.winhandler.ProcessInfo
import io.mockk.mockk
import io.mockk.verify
import java.time.Duration
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
import org.robolectric.shadows.ShadowSystemClock

@OptIn(ExperimentalTestApi::class)
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE) // Real text heights.
@Config(sdk = [34], qualifiers = "w832dp-h384dp-land-xhdpi")
open class QuickMenuTest {
    @get:Rule
    val rule = createComposeRule()

    @get:Rule
    val tmp = TemporaryFolder()
    private val context: Context = ApplicationProvider.getApplicationContext()
    private val sink = mockk<TouchSink>(relaxed = true)

    private var open by mutableStateOf(true)
    private var font by mutableFloatStateOf(1f)
    private var performance by mutableStateOf(PerformanceQuickMenuState())
    private var lsfg by mutableStateOf(LsfgQuickMenuState())
    private var glRenderer: GLRenderer? = null
    private var container: Container? = null
    private var programs = emptyList<ProcessInfo>()
    private var dismissed = 0
    private val picked = mutableListOf<Int>()
    private val programsWanted = mutableListOf<Boolean>()
    private lateinit var input: InputModeManager
    private lateinit var back: OnBackPressedDispatcher

    private companion object {
        val TILE_LABELS = listOf(R.string.keyboard, R.string.fw_paste, R.string.fw_qm_fix_stick, R.string.fw_qm_touch_ui, R.string.fw_touch_wheel, R.string.fw_qm_stats, R.string.fw_qm_voice, R.string.fw_qm_idle_saver)
        var clock = 0L
    }

    private fun text(label: String) = rule.onNodeWithText(label)
    private fun icon(label: String) = rule.onNodeWithContentDescription(label)
    private fun assertOnMain() = text("Paste").assertExists()

    @Before
    fun setUp() {
        // The guard outlives a test, and the clock starts over: without this a Back counts as one of the test before.
        clock += 10
        ShadowSystemClock.advanceBy(Duration.ofSeconds(clock))
        PrefManager.init(context)
        TouchSession.attach(context, sink)
    }

    @After
    fun tearDown() = TouchSession.detach()

    /** By touch buttons don't take focus. */
    private fun pickUpController() = rule.runOnIdle { input.requestInputMode(InputMode.Keyboard) }

    private fun show() = rule.setContent {
        input = LocalInputModeManager.current
        back = LocalOnBackPressedDispatcherOwner.current!!.onBackPressedDispatcher
        CompositionLocalProvider(LocalDensity provides Density(LocalDensity.current.density, font)) {
            PluviaTheme {
                QuickMenu(
                    isVisible = open,
                    onDismiss = { dismissed++; open = false },
                    onItemSelected = { picked += it; it != QuickMenuAction.PERFORMANCE_HUD },
                    glRenderer = glRenderer,
                    container = container,
                    wineProcesses = programs,
                    onToolsVisibilityChanged = { programsWanted += it },
                    performance = performance,
                    lsfg = lsfg,
                )
            }
        }
    }

    /** A renderer without a surface: only its effects are real. */
    private fun glRenderer() = mockk<GLRenderer>(relaxed = true).also { renderer ->
        mapOf("effectComposer" to EffectComposer(renderer), "xServerView" to mockk<XServerViewGL>(relaxed = true)).forEach { (name, value) ->
            GLRenderer::class.java.getDeclaredField(name).apply { isAccessible = true }.set(renderer, value)
        }
    }

    private fun goBack() = rule.runOnIdle { back.onBackPressed() }

    @Test
    fun opensOnTheMainScreenAlsoAfterClosingOnAnotherPage() {
        show()
        assertOnMain()
        text("More").performClick()
        icon("Choose what Stats shows").performClick()
        text("Text outline").assertExists()

        icon("Close").performClick()
        assertEquals(1, dismissed)
        rule.runOnIdle { open = true }
        assertOnMain()
        text("Text outline").assertDoesNotExist()
    }

    @Test
    fun backGoesUpOneLevelAndThenCloses() {
        show()
        text("More").performClick()
        text("Running programs").performClick()
        text("No running EXEs detected.").assertExists()
        assertEquals("the list is read on both pages", listOf(false, true), programsWanted)

        goBack()
        text("Report a problem").assertExists()
        icon("Back").performClick()
        assertOnMain()
        assertEquals(listOf(false, true, false), programsWanted)
        assertEquals(0, dismissed)

        goBack()
        assertEquals(1, dismissed)
    }

    @Test
    fun backAsAKeyAlsoGoesUpOneLevel() {
        show()
        text("More").performClick()
        text("Running programs").performClick()
        fun pressBack() = rule.runOnIdle {
            PluviaApp.events.emit(AndroidEvent.KeyEvent(KeyEvent(KeyEvent.ACTION_DOWN, KeyEvent.KEYCODE_BACK))) { it.any { used -> used } }.also { BackPressGuard.onKeyUp(SystemClock.uptimeMillis()) } == true
        }

        assertTrue(pressBack())
        text("Report a problem").assertExists()
        assertTrue(pressBack())
        assertOnMain()
        assertFalse("the game screen closes the menu", pressBack())
        assertEquals(0, dismissed)
    }

    @Test
    fun exitAsksOnce() {
        show()
        text("Exit").performClick()
        assertTrue(picked.isEmpty())
        text("Sure?").assertExists()
        rule.mainClock.advanceTimeBy(3_100)
        text("Exit").performClick()
        assertTrue("the question went away by itself", picked.isEmpty())

        text("More").performClick()
        goBack()
        text("Exit").performClick()
        assertTrue("so does another page", picked.isEmpty())

        text("Sure?").performClick()
        assertEquals(listOf(QuickMenuAction.EXIT_GAME), picked)
        assertEquals(1, dismissed)
    }

    @Test
    fun aLimitOfItsOwnPicksNoChipAndIsShown() {
        performance = PerformanceQuickMenuState(fpsLimiterTarget = 45, fpsLimiterMax = 120)
        show()
        text("45").assertExists()
        listOf("Off", "30", "40", "60", "120").forEach { text(it).assertIsNotSelected() }
    }

    @Test
    fun theLimitFollowsTheScreenAndTurnsOnWithANumber() {
        val calls = mutableListOf<Any>()
        performance = PerformanceQuickMenuState(fpsLimiterEnabled = false, fpsLimiterMax = 90, onFpsLimiterEnabledChanged = { calls += it }, onFpsLimiterChanged = { calls += it })
        show()
        listOf("30", "40", "60", "90").forEach { text(it).assertIsNotSelected() }
        text("120").assertDoesNotExist()
        text("Off").assertIsSelected()

        text("90").performScrollTo().performClick()
        text("Off").performScrollTo().performClick()
        assertEquals(listOf<Any>(90, true, false), calls)
    }

    @Test
    fun everyStepOfTheLimitCanBeSet() {
        var target = 0
        performance = PerformanceQuickMenuState(fpsLimiterTarget = 60, fpsLimiterMax = 144, onFpsLimiterChanged = { target = it })
        show()
        icon("Set an exact FPS limit").performClick()
        val slider = icon("Target FPS")
        fpsLimiterSteps(144).forEachIndexed { index, step ->
            slider.performSemanticsAction(SemanticsActions.SetProgress) { it(index.toFloat()) }
            rule.waitForIdle()
            rule.mainClock.advanceTimeBy(400)
            assertEquals(step, target)
        }
    }

    @Test
    fun manyStepsOfTheLimitAreAppliedOnce() {
        val applied = mutableListOf<Int>()
        performance = PerformanceQuickMenuState(fpsLimiterTarget = 60, fpsLimiterMax = 144, onFpsLimiterChanged = { applied += it })
        show()
        icon("Set an exact FPS limit").performClick()
        icon("Target FPS").assertExists()
        rule.mainClock.autoAdvance = false
        repeat(6) { step ->
            icon("Target FPS").performSemanticsAction(SemanticsActions.SetProgress) { it(step.toFloat()) }
            rule.waitForIdle()
            rule.mainClock.advanceTimeBy(100)
        }
        icon("Target FPS").assert(hasStateDescription("${fpsLimiterSteps(144)[5]}"))
        assertEquals("nothing while it still moves", emptyList<Int>(), applied)
        rule.mainClock.advanceTimeBy(400)
        assertEquals(listOf(fpsLimiterSteps(144)[5]), applied)
    }

    @Test
    fun aFingerOnTheLimitIsAppliedWhenItLifts() {
        val applied = mutableListOf<Int>()
        performance = PerformanceQuickMenuState(fpsLimiterTarget = 60, fpsLimiterMax = 144, onFpsLimiterChanged = { applied += it })
        show()
        icon("Set an exact FPS limit").performClick()
        val slider = icon("Target FPS")
        slider.performTouchInput {
            down(centerLeft + Offset(40f, 0f))
            repeat(10) { moveBy(Offset(20f, 0f)) }
        }
        rule.mainClock.advanceTimeBy(1_000)
        assertEquals("nothing while the finger is down", emptyList<Int>(), applied)
        slider.performTouchInput { up() }
        rule.waitForIdle()
        assertEquals(1, applied.size)
    }

    @Test
    fun aLimitStillWaitingIsAppliedWhenThePageCloses() {
        val applied = mutableListOf<Int>()
        performance = PerformanceQuickMenuState(fpsLimiterTarget = 60, fpsLimiterMax = 144, onFpsLimiterChanged = { applied += it })
        show()
        icon("Set an exact FPS limit").performClick()
        icon("Target FPS").assertExists()
        rule.mainClock.autoAdvance = false
        icon("Target FPS").performSemanticsAction(SemanticsActions.SetProgress) { it(2f) }
        rule.mainClock.advanceTimeByFrame()
        assertEquals(emptyList<Int>(), applied)
        goBack()
        repeat(4) { rule.mainClock.advanceTimeByFrame() }
        assertEquals(listOf(fpsLimiterSteps(144)[2]), applied)
    }

    @Test
    fun frameGenerationShowsOnlyWhereItRuns() {
        show()
        text("Frame gen").assertDoesNotExist()

        var multiplier = -1
        rule.runOnIdle { lsfg = LsfgQuickMenuState(isAvailable = true, multiplier = 0, onMultiplierChanged = { multiplier = it }) }
        text("Frame gen").assertExists()
        text("3×").performClick()
        assertEquals(3, multiplier)
    }

    @Test
    fun switchesKeepTheMenuOpenAndActionsCloseIt() {
        show()
        text("Stats").assertIsOff().performClick()
        assertEquals(listOf(QuickMenuAction.PERFORMANCE_HUD), picked)

        text("Action bars").assertIsOn().performClick().assertIsOff()
        assertFalse(TouchSettings.bool(context, TouchOption.WHEEL))
        verify { sink.control(Control.WHEEL_OFF) }

        text("Idle saver").assertIsOn().performClick().assertIsOff()
        assertFalse(TouchSettings.batterySaver(context))
        assertEquals(0, dismissed)

        text("Paste").performClick()
        assertEquals(QuickMenuAction.PASTE, picked.last())
        assertEquals(1, dismissed)
    }

    @Test
    fun voiceIsTheMicrophoneByTouch() {
        TouchSettings.set(context, TouchOption.PAD_VOICE, false)
        show()
        text("Voice").assertIsOn().performClick().assertIsOff()
        assertFalse(TouchSettings.bool(context, TouchOption.MIC))
        text("Voice").performClick().assertIsOn()
        assertFalse("the controller's own switch stays", TouchSettings.bool(context, TouchOption.PAD_VOICE))
    }

    @Test
    fun voiceIsItsOwnButtonWithAController() {
        TouchSettings.setUiMode(context, UiMode.PAD)
        TouchSettings.set(context, TouchOption.MIC, false)
        TouchSession.attach(context, sink)
        show()
        text("Voice").assertIsOff().performClick().assertIsOn()
        assertTrue(TouchSettings.bool(context, TouchOption.MIC) && TouchSettings.bool(context, TouchOption.PAD_VOICE))
        text("Voice").performClick().assertIsOff()
        assertFalse("the microphone goes back to what touch had", TouchSettings.bool(context, TouchOption.MIC))
        assertFalse(TouchSettings.bool(context, TouchOption.PAD_VOICE))

        TouchSettings.set(context, TouchOption.MIC, true)
        text("Voice").performClick().assertIsOn()
        text("Voice").performClick().assertIsOff()
        assertTrue("touch keeps its microphone", TouchSettings.bool(context, TouchOption.MIC))
    }

    @Test
    fun whatNeedsTheTouchLayerIsOffWithoutIt() {
        TouchSession.detach()
        show()
        listOf("Fix stick", "Touch UI", "Action bars", "Voice", "Controls", "Picture").forEach { text(it).assertIsNotEnabled() }
        listOf("Keyboard", "Paste", "Stats", "Idle saver", "More").forEach { text(it).assertIsEnabled() }
    }

    @Test
    fun aControllerReachesEachPageAndComesBackToItsButton() {
        glRenderer = glRenderer()
        show()
        pickUpController()
        text("Keyboard").assertIsFocused()
        var focused = "Keyboard"
        listOf("Action bars" to Key.DirectionDown, "Off" to Key.DirectionDown, "Controls" to Key.DirectionDown, "Picture" to Key.DirectionLeft).forEach { (it, key) ->
            text(focused).performKeyInput { pressKey(key) }
            text(it).assertIsFocused()
            focused = it
        }
        listOf("Picture" to "Fine-tune", "Controls" to "Desktop", "More" to "Report a problem").forEach { (button, onPage) ->
            if (button != focused) text(focused).performKeyInput { pressKey(Key.DirectionRight) }
            text(button).assertIsFocused().performKeyInput { pressKey(Key.DirectionCenter) }
            text(onPage).assertExists()
            goBack()
            text(button).assertIsFocused()
            focused = button
        }
        text("More").performKeyInput { pressKey(Key.DirectionRight) }
        text("Exit").assertIsFocused()
    }

    private fun SemanticsNodeInteraction.press() {
        requestFocus()
        performKeyInput { pressKey(Key.DirectionCenter) }
    }

    @Test
    fun aPageStartsOnItsFirstControlAndReturnsToTheOneThatOpenedIt() {
        programs = listOf(ProcessInfo(7, "Wow.exe", 1024, 0, false))
        show()
        pickUpController()
        text("Controls").press()
        text("Auto").assertIsFocused()
        goBack()

        text("More").press()
        text("FPS").assertIsFocused()
        text("Running programs").press()
        icon("End Wow.exe").assertIsFocused()
        goBack()
        text("Running programs").assertIsFocused()
        icon("Choose what Stats shows").press()
        text("S").assertIsFocused()
        goBack()
        icon("Choose what Stats shows").assertIsFocused()
    }

    @Test
    fun pickingUpAControllerAfterATapFindsTheFirstControl() {
        show()
        text("Controls").performClick()
        text("Auto").assertIsNotFocused()
        pickUpController()
        text("Auto").assertIsFocused()
    }

    @Test
    fun aPageWithoutAControlStartsOnTheBackArrow() {
        show()
        pickUpController()
        text("More").press()
        text("Running programs").press()
        rule.waitForIdle()
        rule.mainClock.advanceTimeBy(300)
        icon("Back").assertIsFocused()
    }

    @Test
    fun exitStaysOnScreenWithLargeText() {
        lsfg = LsfgQuickMenuState(isAvailable = true)
        show()
        listOf(1f, 1.15f, 1.3f, 1.5f).forEach { scale ->
            rule.runOnIdle { font = scale }
            text("Exit").assertIsDisplayed().assertHeightIsAtLeast(48.dp)
            val bottom = text("Exit").getUnclippedBoundsInRoot().bottom
            assertTrue("Exit ends at $bottom with text at $scale", bottom <= context.resources.configuration.screenHeightDp.dp)
        }
    }

    @Test
    fun nothingScrollsAtTheNormalTextSize() {
        lsfg = LsfgQuickMenuState(isAvailable = true)
        show()
        val scroll = rule.onNode(hasScrollAction() and !hasAnyAncestor(hasScrollAction())).fetchSemanticsNode()
        assertEquals(0f, scroll.config[SemanticsProperties.VerticalScrollAxisRange].maxValue(), 0f)
    }

    private fun assertMainPageFits(language: String) {
        RuntimeEnvironment.setQualifiers("+$language")
        lsfg = LsfgQuickMenuState(isAvailable = true)
        show()
        listOf(60, 90, 120, 144).forEach { hz ->
            rule.runOnIdle { performance = PerformanceQuickMenuState(fpsLimiterTarget = hz, fpsLimiterMax = hz) }
            rule.waitForIdle()
            val cells = rule.onAllNodes(SemanticsMatcher.expectValue(SemanticsProperties.Role, Role.RadioButton)).fetchSemanticsNodes()
            assertEquals(fpsLimitChoices(hz).size + 1 + 4, cells.size)
            cells.forEach { assertTrue("$language, $hz Hz: a choice is ${it.size.width} px wide", it.size.width >= with(rule.density) { 48.dp.roundToPx() }) }
            text("$hz").assertIsSelected().assertIsDisplayed()
            (TILE_LABELS + R.string.fw_qm_fps_limit + R.string.fw_qm_tab_lsfg).forEach { id ->
                val layout = mutableListOf<TextLayoutResult>()
                text(context.getString(id)).performSemanticsAction(SemanticsActions.GetTextLayoutResult) { it(layout) }
                assertEquals("$language: ${context.getString(id)}", 1, layout.single().lineCount)
                assertFalse("$language, $hz Hz: ${context.getString(id)} is cut", layout.single().isLineEllipsized(0))
            }
            val scroll = rule.onNode(SemanticsMatcher.keyIsDefined(SemanticsProperties.VerticalScrollAxisRange)).fetchSemanticsNode()
            assertEquals("$language, $hz Hz scrolls", 0f, scroll.config[SemanticsProperties.VerticalScrollAxisRange].maxValue(), 0f)
        }
    }

    @Test fun theMainPageFitsEveryScreenRateInEnglish() = assertMainPageFits("en")

    @Test fun theMainPageFitsEveryScreenRateInGerman() = assertMainPageFits("de")

    @Test fun theMainPageFitsEveryScreenRateInRussian() = assertMainPageFits("ru")

    @Test
    fun naturalTakesThePlaceOfAScalingAndTheOtherLooksCombine() {
        var config by mutableStateOf(ScreenEffectsConfig())
        val nav = QuickMenuNav(null, FocusRequester(), FocusRequester(), {}, {}, {})
        rule.setContent { PluviaTheme { PicturePage(nav, config, { config = it }, VULKAN_UPSCALING_MODES, hasNatural = true) } }
        text("FSR").performScrollTo().performClick().assertIsSelected()
        text("None").performScrollTo().assertIsSelected()

        text("Vivid").performScrollTo().performClick().assertIsOn()
        text("CRT").performScrollTo().performClick().assertIsOn()
        text("None").assertIsNotSelected()
        text("FSR").assertIsSelected()

        text("Natural").performScrollTo().performClick().assertIsOn()
        listOf("Off", "FSR", "FSR Fit", "DLS", "Nearest", "Linear", "Fill", "Stretch").forEach { text(it).assertIsNotSelected() }
        assertEquals(ScreenEffectsConfig(scalingMode = ScreenEffectsConfig.SCALING_MODE_NATURAL, enableVivid = true, enableCRT = true), config)
        text("Linear").performScrollTo().performClick()
        text("Natural").performScrollTo().assertIsOff().performClick()

        text("None").performScrollTo().performClick().assertIsSelected()
        assertEquals(ScreenEffectsConfig(), config)

        text("Fill").performScrollTo().performClick()
        text("Vivid").performScrollTo().performClick()
        text("None").performScrollTo().performClick()
        assertEquals("None leaves the scaling alone", ScreenEffectsConfig(scalingMode = ScreenEffectsConfig.SCALING_MODE_FILL), config)
        icon("Reset picture").performClick()
        assertEquals(ScreenEffectsConfig(), config)
    }

    @Test
    fun aPictureChangeIsAppliedAndSaved() {
        val renderer = glRenderer().also { glRenderer = it }
        val root = tmp.newFolder("container")
        val game = Container("c1").apply { rootDir = root }.also { container = it }
        show()
        text("Picture").performClick()
        text("DLS").assertDoesNotExist()
        text("Natural").assertDoesNotExist()
        text("Toon").performScrollTo().performClick()
        rule.waitForIdle()
        assertNotNull(renderer.effectComposer.getEffect(ToonEffect::class.java))
        rule.mainClock.advanceTimeBy(400)
        rule.waitForIdle()
        assertEquals("true", game.getExtra(ScreenEffectsConfig.KEY_ENABLE_TOON))
    }

    @Test
    fun leavingRightAfterAPictureChangeSavesItOnce() {
        glRenderer = glRenderer()
        var saves = 0
        val game = object : Container("c1") {
            override fun saveData() { saves++ }
        }.also { container = it }
        fun openPicture() = text("Picture").performClick()
        show()
        openPicture()
        icon("Back").performClick()
        rule.waitForIdle()
        assertEquals("nothing changed", 0, saves)

        openPicture()
        text("Toon").performScrollTo().performClick()
        icon("Back").performClick()
        rule.waitForIdle()
        assertEquals("true", game.getExtra(ScreenEffectsConfig.KEY_ENABLE_TOON))
        assertEquals(1, saves)

        openPicture()
        text("CRT").performScrollTo().performClick()
        icon("Close").performClick()
        rule.waitForIdle()
        assertEquals("true", game.getExtra(ScreenEffectsConfig.KEY_ENABLE_CRT))
        assertEquals(2, saves)

        rule.runOnIdle { open = true }
        openPicture()
        text("Vivid").performScrollTo().performClick()
        rule.waitForIdle()
        rule.mainClock.advanceTimeBy(400)
        icon("Back").performClick()
        rule.waitForIdle()
        assertEquals("saved while open, not again on the way out", 3, saves)
    }

    @Test
    fun theVoiceButtonInControlsNeedsTheMicrophone() {
        TouchSettings.setUiMode(context, UiMode.PAD)
        TouchSettings.set(context, TouchOption.MIC, false)
        TouchSettings.set(context, TouchOption.PAD_VOICE, true)
        TouchSession.attach(context, sink)
        var refreshes = 0
        TouchSession.listen { refreshes++ }
        show()
        text("Controls").performClick()
        text("Voice button").assertIsOff().performClick().assertIsOn()
        assertTrue(TouchSettings.bool(context, TouchOption.MIC) && TouchSettings.bool(context, TouchOption.PAD_VOICE))
        assertEquals(1, refreshes)

        text("Voice button").performClick().assertIsOff()
        assertFalse("the microphone goes back to what touch had", TouchSettings.bool(context, TouchOption.MIC))
        assertFalse(TouchSettings.bool(context, TouchOption.PAD_VOICE))
        text("On-screen keyboard").performClick()
        assertEquals(3, refreshes)
    }
}

/** The same on a short phone. */
@Config(sdk = [34], qualifiers = "w640dp-h360dp-land-xhdpi")
class QuickMenuShortScreenTest : QuickMenuTest()
