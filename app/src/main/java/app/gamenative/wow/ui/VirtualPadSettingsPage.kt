package app.gamenative.wow.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.compose.ui.viewinterop.AndroidView
import app.gamenative.R
import app.gamenative.wow.touch.VirtualGamepadDeckView
import app.gamenative.wow.touch.VirtualPadConfig
import app.gamenative.wow.touch.VirtualPadOrientation
import app.gamenative.wow.touch.VirtualPadPrefs
import app.gamenative.wow.touch.VirtualPadStickLayout
import app.gamenative.wow.touch.VirtualPadWideMode
import app.gamenative.wow.ui.components.FwButton
import app.gamenative.wow.ui.components.FwButtonKind
import app.gamenative.wow.ui.components.FwChoiceRow
import app.gamenative.wow.ui.components.FwGroup
import app.gamenative.wow.ui.components.FwIcons
import app.gamenative.wow.ui.components.FwSettingRow
import app.gamenative.wow.ui.components.FwSlider
import app.gamenative.wow.ui.components.FwSwitchRow
import app.gamenative.wow.ui.components.keepInnerFocus
import app.gamenative.wow.ui.theme.Fw
import java.util.Locale
import kotlin.math.roundToInt

/** Settings › Controls › Virtual pad: full customization with live interactive handheld preview. */
@Composable
internal fun VirtualPadSettingsPage(onClose: () -> Unit) {
    val context = LocalContext.current
    var config by remember { mutableStateOf(VirtualPadPrefs.load(context)) }
    fun update(transform: VirtualPadConfig.() -> VirtualPadConfig) {
        val next = config.transform().clamped()
        if (next == config) return
        config = next
        VirtualPadPrefs.save(context, next)
    }

    SettingsPageHeader(stringResource(R.string.fw_qm_ui_mode_virtual_pad), onClose)

    Column(
        Modifier
            .fillMaxSize()
            .verticalScroll(rememberScrollState())
            .keepInnerFocus()
            .padding(start = 21.dp, end = 21.dp, top = 12.dp, bottom = if (NextPlay.pending) 40.dp else 16.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Text(stringResource(R.string.fw_vpad_hint), style = Fw.Secondary)

        VirtualPadLivePreview(config)

        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            SettingsHeading(stringResource(R.string.fw_vpad_section_screen))
            FwGroup {
                FwChoiceRow(
                    title = stringResource(R.string.fw_vpad_orientation),
                    options = listOf(
                        stringResource(R.string.fw_vpad_orient_auto),
                        stringResource(R.string.fw_vpad_orient_portrait),
                        stringResource(R.string.fw_vpad_orient_landscape),
                    ),
                    selected = VirtualPadOrientation.entries.indexOf(config.orientation),
                    onSelect = { idx -> update { copy(orientation = VirtualPadOrientation.entries[idx]) } },
                    icon = FwIcons.Phone,
                )

                FwChoiceRow(
                    title = stringResource(R.string.fw_vpad_wide_mode),
                    options = listOf(
                        stringResource(R.string.fw_vpad_wide_split),
                        stringResource(R.string.fw_vpad_wide_overlay),
                    ),
                    selected = VirtualPadWideMode.entries.indexOf(config.wideMode),
                    onSelect = { idx -> update { copy(wideMode = VirtualPadWideMode.entries[idx]) } },
                    icon = FwIcons.Resolution,
                )

                FwSwitchRow(
                    title = stringResource(R.string.fw_vpad_ds_mode),
                    checked = config.dsMode,
                    onCheckedChange = { on -> update { copy(dsMode = on) } },
                    subtitle = stringResource(R.string.fw_vpad_ds_mode_sub),
                    icon = FwIcons.Layout,
                )

                FwSettingRow(
                    title = stringResource(R.string.fw_vpad_ds_center),
                    modifier = Modifier
                        .alpha(if (config.dsMode) 1f else 0.5f)
                        .semantics(mergeDescendants = true) {},
                    icon = FwIcons.Resolution,
                ) {
                    val pct = (config.dsCenterWidth * 100f).roundToInt()
                    FwSlider(
                        value = pct.toFloat(),
                        range = (VirtualPadConfig.MIN_DS_CENTER_WIDTH * 100f)..(VirtualPadConfig.MAX_DS_CENTER_WIDTH * 100f),
                        step = 2f,
                        onChange = { v -> update { copy(dsCenterWidth = v.roundToInt() / 100f) } },
                        valueLabel = "$pct%",
                        modifier = Modifier.width(200.dp),
                    )
                }

                FwSwitchRow(
                    title = stringResource(R.string.fw_vpad_follow_hinge),
                    checked = config.followHinge,
                    onCheckedChange = { on -> update { copy(followHinge = on) } },
                    icon = FwIcons.Layout,
                )

                FwSettingRow(
                    title = stringResource(R.string.fw_vpad_game_height),
                    modifier = Modifier.semantics(mergeDescendants = true) {},
                    icon = FwIcons.RenderScale,
                ) {
                    val pct = (config.gameHeightFraction * 100f).roundToInt()
                    FwSlider(
                        value = pct.toFloat(),
                        range = (VirtualPadConfig.MIN_GAME_HEIGHT * 100f)..(VirtualPadConfig.MAX_GAME_HEIGHT * 100f),
                        step = 1f,
                        onChange = { v -> update { copy(gameHeightFraction = v.roundToInt() / 100f) } },
                        valueLabel = "$pct%",
                        modifier = Modifier.width(200.dp),
                    )
                }
            }
        }

        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            SettingsHeading(stringResource(R.string.fw_vpad_section_controls))
            FwGroup {
                FwChoiceRow(
                    title = stringResource(R.string.fw_vpad_stick_layout),
                    options = listOf(
                        stringResource(R.string.fw_vpad_layout_classic),
                        stringResource(R.string.fw_vpad_layout_xbox),
                    ),
                    selected = VirtualPadStickLayout.entries.indexOf(config.stickLayout),
                    onSelect = { idx -> update { copy(stickLayout = VirtualPadStickLayout.entries[idx]) } },
                    icon = FwIcons.Controller,
                )

                FwSettingRow(
                    title = stringResource(R.string.fw_vpad_button_size),
                    modifier = Modifier.semantics(mergeDescendants = true) {},
                    icon = FwIcons.RenderScale,
                ) {
                    FwSlider(
                        value = config.buttonScale,
                        range = VirtualPadConfig.MIN_BUTTON_SCALE..VirtualPadConfig.MAX_BUTTON_SCALE,
                        step = 0.05f,
                        onChange = { v -> update { copy(buttonScale = (v * 20f).roundToInt() / 20f) } },
                        valueLabel = "%.2f×".format(Locale.US, config.buttonScale),
                        modifier = Modifier.width(200.dp),
                    )
                }

                FwSettingRow(
                    title = stringResource(R.string.fw_vpad_stick_size),
                    modifier = Modifier.semantics(mergeDescendants = true) {},
                    icon = FwIcons.RenderScale,
                ) {
                    FwSlider(
                        value = config.stickScale,
                        range = VirtualPadConfig.MIN_STICK_SCALE..VirtualPadConfig.MAX_STICK_SCALE,
                        step = 0.05f,
                        onChange = { v -> update { copy(stickScale = (v * 20f).roundToInt() / 20f) } },
                        valueLabel = "%.2f×".format(Locale.US, config.stickScale),
                        modifier = Modifier.width(200.dp),
                    )
                }

                FwSettingRow(
                    title = stringResource(R.string.fw_vpad_camera_sens),
                    modifier = Modifier
                        .alpha(if (config.showRightStick) 1f else 0.5f)
                        .semantics(mergeDescendants = true) {},
                    icon = FwIcons.Fast,
                ) {
                    FwSlider(
                        value = config.cameraSensitivity,
                        range = VirtualPadConfig.MIN_CAMERA_SENS..VirtualPadConfig.MAX_CAMERA_SENS,
                        step = 0.05f,
                        onChange = { v -> update { copy(cameraSensitivity = (v * 20f).roundToInt() / 20f) } },
                        valueLabel = "%.2f×".format(Locale.US, config.cameraSensitivity),
                        modifier = Modifier.width(200.dp),
                    )
                }

                FwSettingRow(
                    title = stringResource(R.string.fw_vpad_deadzone),
                    modifier = Modifier.semantics(mergeDescendants = true) {},
                    icon = FwIcons.Tune,
                ) {
                    val pct = (config.stickDeadzone * 100f).roundToInt()
                    FwSlider(
                        value = pct.toFloat(),
                        range = 0f..(VirtualPadConfig.MAX_DEADZONE * 100f),
                        step = 1f,
                        onChange = { v -> update { copy(stickDeadzone = v.roundToInt() / 100f) } },
                        valueLabel = "$pct%",
                        modifier = Modifier.width(200.dp),
                    )
                }
            }
        }

        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            SettingsHeading(stringResource(R.string.fw_vpad_section_options))
            FwGroup {
                FwSwitchRow(
                    title = stringResource(R.string.fw_vpad_trigger_latch),
                    checked = config.triggerLatch,
                    onCheckedChange = { on -> update { copy(triggerLatch = on) } },
                    subtitle = stringResource(R.string.fw_vpad_trigger_latch_sub),
                    icon = FwIcons.Lock,
                )

                FwSwitchRow(
                    title = stringResource(R.string.fw_vpad_show_rstick),
                    checked = config.showRightStick,
                    onCheckedChange = { on -> update { copy(showRightStick = on) } },
                    icon = FwIcons.Gesture,
                )

                FwSwitchRow(
                    title = stringResource(R.string.fw_vpad_show_clicks),
                    checked = config.showStickClicks,
                    onCheckedChange = { on -> update { copy(showStickClicks = on) } },
                    icon = FwIcons.Touch,
                )

                FwSettingRow(
                    title = stringResource(R.string.fw_vpad_overlay_opacity),
                    modifier = Modifier
                        .alpha(if (config.wideMode == VirtualPadWideMode.OVERLAY) 1f else 0.5f)
                        .semantics(mergeDescendants = true) {},
                    icon = FwIcons.Brightness,
                ) {
                    val pct = (config.overlayOpacity * 100f).roundToInt()
                    FwSlider(
                        value = pct.toFloat(),
                        range = (VirtualPadConfig.MIN_OVERLAY_OPACITY * 100f)..100f,
                        step = 5f,
                        onChange = { v -> update { copy(overlayOpacity = v.roundToInt() / 100f) } },
                        valueLabel = "$pct%",
                        modifier = Modifier.width(200.dp),
                    )
                }
            }
        }

        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.End) {
            FwButton(
                text = stringResource(R.string.fw_vpad_reset),
                onClick = { config = VirtualPadPrefs.reset(context) },
                kind = FwButtonKind.Ghost,
            )
        }
    }
}

/** Interactive miniature handheld preview reflecting split %, stick layout, button/stick scale and toggles live. */
@Composable
private fun VirtualPadLivePreview(config: VirtualPadConfig) {
    val shape = RoundedCornerShape(14.dp)
    val portraitPreview = config.orientation == VirtualPadOrientation.PORTRAIT
    val totalHeight = if (portraitPreview) 320.dp else 240.dp
    val previewModifier = if (portraitPreview) Modifier.width(220.dp).height(totalHeight) else Modifier.fillMaxWidth().height(totalHeight)

    Box(Modifier.fillMaxWidth(), contentAlignment = Alignment.Center) {
        Column(
            previewModifier
                .clip(shape)
                .background(Color(0xFF050608))
                .border(1.dp, Fw.DialogLine, shape),
        ) {
            val gameWeight = config.gameHeightFraction.coerceIn(0.35f, 0.60f)
            Box(
                Modifier
                    .fillMaxWidth()
                    .weight(gameWeight)
                    .background(
                        Brush.verticalGradient(
                            listOf(Color(0xFF14273A), Color(0xFF0B1622)),
                        ),
                    ),
                contentAlignment = Alignment.Center,
            ) {
                Text(
                    text = "${stringResource(R.string.fw_vpad_preview_game)} (${(gameWeight * 100f).roundToInt()}%)",
                    style = Fw.Data,
                    color = Color(0xCCDCE4F0),
                )
            }

            AndroidView(
                factory = { ctx ->
                    VirtualGamepadDeckView(ctx, onState = {}, onQuickMenu = {}, onToggleKeyboard = {}).apply {
                        previewMode = true
                        dsMode = config.dsMode
                        overlayMode = false
                        this.config = config
                    }
                },
                update = { view ->
                    view.previewMode = true
                    view.dsMode = config.dsMode
                    view.overlayMode = false
                    view.config = config
                },
                modifier = Modifier
                    .fillMaxWidth()
                    .weight(1f - gameWeight),
            )
        }
    }
}
