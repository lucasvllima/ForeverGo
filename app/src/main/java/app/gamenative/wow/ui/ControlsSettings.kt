package app.gamenative.wow.ui

import androidx.annotation.StringRes
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.focus.focusProperties
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.scale
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.graphics.vector.addPathNodes
import androidx.compose.ui.graphics.vector.toPath
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import app.gamenative.R
import app.gamenative.ui.component.UiModeLabels
import app.gamenative.wow.input.ControllerPaddles
import app.gamenative.wow.input.KeyboardAppTyping
import app.gamenative.wow.touch.TouchLayoutStore
import app.gamenative.wow.touch.TouchOption
import app.gamenative.wow.touch.TouchSettings
import app.gamenative.wow.touch.TouchSpec
import app.gamenative.wow.touch.UiMode
import app.gamenative.wow.ui.components.FwButton
import app.gamenative.wow.ui.components.FwButtonKind
import app.gamenative.wow.ui.components.FwGroup
import app.gamenative.wow.ui.components.FwIcons
import app.gamenative.wow.ui.components.FwNavRow
import app.gamenative.wow.ui.components.FwPickCard
import app.gamenative.wow.ui.components.FwSettingRow
import app.gamenative.wow.ui.components.FwSlider
import app.gamenative.wow.ui.components.FwSwitchRow
import app.gamenative.wow.ui.components.LocalTips
import app.gamenative.wow.ui.components.keepInnerFocus
import app.gamenative.wow.ui.theme.Fw
import com.winlator.inputcontrols.ControllerManager
import java.util.Locale
import kotlin.math.roundToInt

/** Settings, Controls. */
@Composable
internal fun ControlsPane(onOpen: (SettingsPage) -> Unit) {
    val context = LocalContext.current
    var mode by remember { mutableStateOf(TouchSettings.uiMode(context)) }
    var vibration by remember { mutableStateOf(TouchSettings.bool(context, TouchOption.HAPTICS)) }
    val gestures = remember { GESTURES.count { TouchSettings.bool(context, it) } }

    val twoColumns = !isOneColumn()
    val tall = if (twoColumns) Modifier.heightIn(min = 64.dp) else Modifier

    // The label is nearer to its cards than the cards are to the rest.
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        SettingsHeading(stringResource(R.string.fw_set_play_with), stringResource(R.string.fw_set_play_with_tip))

        // The same UI mode as the in-game Quick Menu.
        Row(Modifier.height(IntrinsicSize.Min).selectableGroup(), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            UiMode.entries.forEach { choice ->
                FwPickCard(
                    title = stringResource(UiModeLabels.getValue(choice)),
                    selected = choice == mode,
                    onClick = {
                        mode = choice
                        TouchSettings.setUiMode(context, choice)
                    },
                    modifier = Modifier.weight(1f).fillMaxHeight().heightIn(min = 68.dp),
                    icon = UI_MODE_ICONS.getValue(choice),
                    tall = true,
                    tight = !twoColumns,
                )
            }
        }
    }

    MicrophoneSection { voiceChat, problem ->
        SettingsPair(
            {
                FwGroup {
                    FwNavRow(stringResource(R.string.fw_touch_controls), { onOpen(SettingsPage.TOUCH) }, tall, tip = stringResource(R.string.fw_set_touch_controls_tip), icon = FwIcons.Layout)

                    FwNavRow(
                        stringResource(R.string.fw_qm_ui_mode_pad),
                        { onOpen(SettingsPage.CONTROLLER) },
                        tall,
                        value = stringResource(if (connectedController() != null) R.string.fw_set_connected else R.string.fw_set_not_connected),
                        tip = stringResource(R.string.fw_set_controller_tip),
                        icon = FwIcons.Controller,
                    )

                    voiceChat(tall)

                    if (!twoColumns) problem?.invoke()
                }
            },
            {
                FwGroup {
                    FwNavRow(
                        stringResource(R.string.fw_set_gestures),
                        { onOpen(SettingsPage.GESTURES) },
                        tall,
                        value = stringResource(R.string.fw_set_gestures_on, gestures),
                        tip = stringResource(R.string.fw_set_gestures_tip),
                        icon = FwIcons.Gesture,
                    )

                    FwNavRow(stringResource(R.string.keyboard), { onOpen(SettingsPage.KEYBOARD) }, tall, tip = stringResource(R.string.fw_set_keyboard_tip), icon = FwIcons.Keyboard)

                    FwSwitchRow(
                        stringResource(R.string.fw_set_vibration),
                        vibration,
                        {
                            vibration = it
                            TouchSettings.set(context, TouchOption.HAPTICS, it)
                        },
                        tall,
                        tip = stringResource(R.string.fw_set_vibration_tip),
                        icon = FwIcons.Vibration,
                    )
                }
            },
        )

        // In the left card it would push the rows of the two cards out of line.
        if (twoColumns && problem != null) FwGroup { problem() }
    }
}

private val UI_MODE_ICONS = mapOf(UiMode.AUTO to FwIcons.Auto, UiMode.TOUCH to FwIcons.Touch, UiMode.PAD to FwIcons.Controller, UiMode.DESKTOP to FwIcons.Desktop)

/** The first connected controller's name, kept up to date while it's shown. */
@Composable
private fun connectedController(): String? {
    val manager = remember { ControllerManager.getInstance() }
    var name by remember { mutableStateOf(manager.detectedDevices.firstOrNull()?.name) }
    DisposableEffect(manager) {
        val listener = ControllerManager.OnSlotsChangedListener { name = manager.detectedDevices.firstOrNull()?.name }
        manager.addOnSlotsChangedListener(listener)
        onDispose { manager.removeOnSlotsChangedListener(listener) }
    }
    return name
}

private val GESTURES = listOf(TouchOption.TWO_FINGER_TURN, TouchOption.KB_SWIPE, TouchOption.STICK_AUTORUN)

/** Settings, Controls, Gestures: the same saved options as in Touch controls, with a drawing of each. */
@Composable
internal fun GesturesPage(onBack: () -> Unit) {
    val context = LocalContext.current
    val on = remember { mutableStateMapOf<TouchOption, Boolean>().apply { GESTURES.forEach { put(it, TouchSettings.bool(context, it)) } } }
    val card: @Composable (TouchOption, Int, Int, @Composable () -> Unit) -> Unit = { option, title, tip, art ->
        SettingsSwitchCard(
            stringResource(title),
            on[option] == true,
            {
                on[option] = it
                TouchSettings.set(context, option, it)
            },
            Modifier.fillMaxWidth(),
            tip = stringResource(tip),
            art = art,
        )
    }
    SettingsPageHeader(stringResource(R.string.fw_set_gestures), onBack) {
        if (LocalTips.current) Text(stringResource(R.string.fw_set_gestures_when), style = Fw.Data)
    }

    SettingsPair(
        { card(TouchOption.TWO_FINGER_TURN, R.string.fw_set_turn, R.string.fw_set_turn_tip) { GestureArt(Modifier.fillMaxWidth()) { drawTurn() } } },
        { card(TouchOption.STICK_AUTORUN, R.string.fw_set_auto_run, R.string.fw_set_auto_run_tip) { GestureArt(Modifier.fillMaxWidth()) { drawAutoRun() } } },
    )

    OpenerCard()
}

/** A drawing on the board's 184 by 88 grid. */
@Composable
private fun GestureArt(modifier: Modifier = Modifier, draw: DrawScope.() -> Unit) {
    Box(modifier.padding(top = 8.dp), contentAlignment = Alignment.Center) { Canvas(Modifier.size(184.dp, 88.dp)) { scale(density, Offset.Zero, draw) } }
}

private val ART_LINE = Stroke(3f, cap = StrokeCap.Round, join = StrokeJoin.Round)
private val TURN_ARROWS = addPathNodes("M52 44H26m8-8-8 8 8 8M132 44h26m-8-8 8 8-8 8M92 26V10m-6 6 6-6 6 6M92 62v16m-6-6 6 6 6-6").toPath()
private val AUTO_RUN_ARROW = addPathNodes("M130 40V14m-8 8 8-8 8 8").toPath()

private fun DrawScope.drawTurn() {
    drawPath(TURN_ARROWS, Fw.Sky, style = ART_LINE)
    drawCircle(Fw.Brass, 10f, Offset(78f, 44f))
    drawCircle(Fw.Brass, 10f, Offset(106f, 44f))
}

private fun DrawScope.drawAutoRun() {
    drawCircle(Fw.SwitchOff, 34f, Offset(92f, 50f), style = Stroke(3f))
    drawCircle(Fw.Brass, 15f, Offset(92f, 26f))
    drawPath(AUTO_RUN_ARROW, Fw.Sky, style = ART_LINE)
}

/** Settings, Controls, Controller: the test, and back paddles on a handheld that copy a pad button (#102). */
@Composable
internal fun ControllerPage(onOpenControllerTest: () -> Unit, onBack: () -> Unit) {
    val context = LocalContext.current
    var left by remember { mutableStateOf(ControllerPaddles.get(context, false)) }
    var right by remember { mutableStateOf(ControllerPaddles.get(context, true)) }
    val choices = ControllerPaddles.CHOICES
    // Same order as CHOICES.
    val labels = listOf(stringResource(R.string.fw_paddle_off), "A", "B", "X", "Y", "LB", "RB", "L3", "R3", "View", "Menu")
    fun cycle(rightPaddle: Boolean, current: Int): Int {
        val next = choices[(choices.indexOf(current) + 1) % choices.size]
        ControllerPaddles.set(context, rightPaddle, next)
        return next
    }
    val paddle: @Composable (Int, Int, () -> Unit) -> Unit = { title, button, onClick ->
        FwSettingRow(stringResource(title), onClick = onClick, tip = stringResource(R.string.fw_set_paddle_tip), icon = FwIcons.Layout) {
            // Only the look of a button: the whole row is one stop.
            FwButton(labels[choices.indexOf(button).coerceAtLeast(0)], onClick, Modifier.widthIn(min = 72.dp).focusProperties { canFocus = false }, kind = FwButtonKind.Ghost, small = true)
        }
    }
    SettingsPageHeader(stringResource(R.string.fw_qm_ui_mode_pad), onBack) {
        connectedController()?.let { Text(it, style = Fw.Data, modifier = Modifier.widthIn(max = 240.dp), maxLines = 1, overflow = TextOverflow.Ellipsis) }
    }

    FwGroup { FwNavRow(stringResource(R.string.fw_set_test_controller), onOpenControllerTest, tip = stringResource(R.string.fw_set_test_controller_hint), icon = FwIcons.Controller) }

    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        SettingsHeading(stringResource(R.string.fw_paddles))

        FwGroup {
            paddle(R.string.fw_paddle_left, left) { left = cycle(false, left) }

            paddle(R.string.fw_paddle_right, right) { right = cycle(true, right) }
        }
    }

    SettingsNote(stringResource(R.string.fw_paddles_explanation))
}

/** Settings, Controls, Keyboard: type Korean, Japanese or Chinese on a Bluetooth or USB keyboard (#101). */
@Composable
internal fun KeyboardPage(onBack: () -> Unit) {
    val context = LocalContext.current
    var enabled by remember { mutableStateOf(KeyboardAppTyping.isEnabled(context)) }
    SettingsPageHeader(stringResource(R.string.keyboard), onBack)

    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        SettingsHeading(stringResource(R.string.fw_physical_keyboard))

        FwGroup {
            FwSwitchRow(
                stringResource(R.string.fw_physical_keyboard_through_keyboard_app),
                enabled,
                {
                    KeyboardAppTyping.setEnabled(context, it)
                    enabled = it
                },
                icon = FwIcons.Keyboard,
            )
        }
    }

    SettingsNote(stringResource(R.string.fw_physical_keyboard_through_keyboard_app_explanation))
}

private class TouchRow(val option: TouchOption, @StringRes val label: Int, val icon: ImageVector, val parent: TouchOption? = null)

/** Each list is one card. */
private val TOUCH_GROUPS = listOf(
    listOf(
        TouchRow(TouchOption.STICK, R.string.fw_touch_stick, FwIcons.Layout),
        TouchRow(TouchOption.STICK_AUTORUN, R.string.fw_touch_stick_autorun, FwIcons.AutoRun, TouchOption.STICK),
        TouchRow(TouchOption.STICK_LOCK, R.string.fw_touch_stick_lock, FwIcons.Lock, TouchOption.STICK),
    ),
    listOf(
        TouchRow(TouchOption.KEY_BUTTONS, R.string.fw_touch_key_buttons, FwIcons.Touch),
        TouchRow(TouchOption.MOD_LATCH, R.string.fw_touch_mod_latch, FwIcons.Keyboard),
        TouchRow(TouchOption.MIC, R.string.fw_touch_mic, FwIcons.Mic),
    ),
    listOf(
        TouchRow(TouchOption.TWO_FINGER_TURN, R.string.fw_touch_two_finger_turn, FwIcons.Gesture),
        TouchRow(TouchOption.HAPTICS, R.string.fw_touch_haptics, FwIcons.Vibration),
        TouchRow(TouchOption.PAD_HANDOFF, R.string.fw_touch_pad_handoff, FwIcons.Controller),
    ),
)

@Composable
internal fun TouchControlsPage(onClose: () -> Unit) {
    val context = LocalContext.current
    val values = remember { mutableStateMapOf<TouchOption, Boolean>().apply { (TOUCH_GROUPS.flatten().map { it.option } + TouchOption.ADDON_UI).forEach { put(it, TouchSettings.bool(context, it)) } } }
    fun on(option: TouchOption) = values[option] == true
    fun change(option: TouchOption, value: Boolean) {
        TouchSettings.set(context, option, value)
        values[option] = value
    }
    SettingsPageHeader(stringResource(R.string.fw_touch_controls), onClose)

    Column(
        // The end of the page can scroll clear of "Saved for next Play".
        Modifier.fillMaxSize().verticalScroll(rememberScrollState()).keepInnerFocus().padding(start = 21.dp, end = 21.dp, top = 12.dp, bottom = if (NextPlay.pending) 40.dp else 12.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Text(stringResource(R.string.fw_touch_controls_hint), style = Fw.Secondary)

        FwGroup {
            FwSwitchRow(stringResource(R.string.fw_set_touch_ui), on(TouchOption.ADDON_UI), { change(TouchOption.ADDON_UI, it) }, subtitle = stringResource(R.string.fw_touch_change_in_game), icon = FwIcons.Phone)
        }

        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            SettingsHeading(stringResource(R.string.fw_touch_group_overlay))

            Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                TOUCH_GROUPS.forEach { rows -> TouchGroup(rows, ::on, ::change) }

                OpenerCard()
            }
        }
    }
}

@Composable
private fun TouchGroup(rows: List<TouchRow>, on: (TouchOption) -> Boolean, onChange: (TouchOption, Boolean) -> Unit) {
    FwGroup {
        rows.forEach { row ->
            val option = row.option
            val parent = row.parent
            // Dimmed rows still work: `enabled = false` would swallow the press.
            FwSwitchRow(stringResource(row.label), on(option), { onChange(option, it) }, if (parent == null) Modifier else dependent(on(parent)), icon = row.icon)

            if (option == TouchOption.STICK) {
                TouchScaleRow(R.string.fw_touch_stick_size, listOf("stick"), on(option))

                StickDeadzoneRow(on(option))
            }

            if (option == TouchOption.KEY_BUTTONS) TouchScaleRow(R.string.fw_touch_key_size, TouchLayoutStore.KEY_IDS, on(option))
        }
    }
}

/** A row that only does something while the one above it is on. */
private fun dependent(active: Boolean) = Modifier.padding(start = 16.dp).alpha(if (active) 1f else 0.5f)

/** Size of an Android-owned control, kept in the touch layout. Several ids share one row (both key buttons). */
@Composable
private fun TouchScaleRow(@StringRes label: Int, ids: List<String>, enabled: Boolean) {
    val context = LocalContext.current
    var scale by remember { mutableStateOf(TouchLayoutStore.scaleOf(context, ids.first())) }
    val range = TouchLayoutStore.scaleRange(ids.first())
    fun apply(raw: Float) {
        val next = ((raw.coerceIn(range.start, range.endInclusive) * 20).roundToInt() / 20f).coerceIn(range.start, range.endInclusive)
        if (next == scale) return
        scale = next
        ids.forEach { TouchLayoutStore.setScale(context, it, next) }
    }
    FwSettingRow(title = stringResource(label), modifier = dependent(enabled).semantics(mergeDescendants = true) {}, icon = FwIcons.RenderScale) {
        FwSlider(
            value = scale,
            range = range,
            step = 0.05f,
            onChange = { apply(it) },
            valueLabel = "%.2f×".format(Locale.US, scale),
            modifier = Modifier.width(200.dp),
        )
    }
}

/** Stick dead zone in whole percent; the overlay reads it when the game starts. */
@Composable
private fun StickDeadzoneRow(enabled: Boolean) {
    val context = LocalContext.current
    var percent by remember { mutableStateOf((TouchSettings.stickDeadzone(context) * 100).roundToInt()) }
    FwSettingRow(title = stringResource(R.string.fw_touch_stick_deadzone), modifier = dependent(enabled).semantics(mergeDescendants = true) {}, icon = FwIcons.Tune) {
        FwSlider(
            value = percent.toFloat(),
            range = 0f..TouchSpec.STICK_DEADZONE_MAX * 100,
            step = 1f,
            onChange = { raw ->
                val next = raw.roundToInt()
                if (next == percent) return@FwSlider
                percent = next
                TouchSettings.setStickDeadzone(context, next / 100f)
            },
            valueLabel = "$percent%",
            modifier = Modifier.width(200.dp),
        )
    }
}
