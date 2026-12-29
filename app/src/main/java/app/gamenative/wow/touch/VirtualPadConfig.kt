package app.gamenative.wow.touch

import android.content.Context
import kotlin.math.roundToInt

enum class VirtualPadOrientation(val key: String) {
    AUTO("auto"),
    PORTRAIT("portrait"),
    LANDSCAPE("landscape"),
}

enum class VirtualPadStickLayout(val key: String) {
    CLASSIC("classic"), // D-Pad top-left, ABXY top-right, L/R sticks below (handheld / PlayStation)
    XBOX("xbox"),       // Left Stick top-left, ABXY top-right, D-Pad lower-left, Right Stick lower-right
}

enum class VirtualPadWideMode(val key: String) {
    SPLIT("split"),     // Always split top screen / bottom OLED controller (never overlaps the game)
    OVERLAY("overlay"), // Full-screen game with translucent edge controls in wide landscape
}

/**
 * Pure configuration snapshot for Virtual pad mode, stored in `wow_settings` SharedPreferences.
 * Every field is bounded so old/corrupt prefs cannot break geometry.
 */
data class VirtualPadConfig(
    val orientation: VirtualPadOrientation = VirtualPadOrientation.AUTO,
    val wideMode: VirtualPadWideMode = VirtualPadWideMode.SPLIT,
    val stickLayout: VirtualPadStickLayout = VirtualPadStickLayout.CLASSIC,
    val followHinge: Boolean = true,
    /** Fraction of screen height given to the top game viewport (0.35..0.60). */
    val gameHeightFraction: Float = DEFAULT_GAME_HEIGHT,
    /** Scale multiplier for D-Pad, ABXY, shoulder & system buttons (0.75..1.35). */
    val buttonScale: Float = 1f,
    /** Scale multiplier for Left & Right analog sticks (0.75..1.40). */
    val stickScale: Float = 1f,
    /** Multiplier applied to Right Stick camera deflection (0.50..2.00). */
    val cameraSensitivity: Float = 1f,
    /** Radial deadzone fraction for both sticks (0.00..0.25). */
    val stickDeadzone: Float = DEFAULT_DEADZONE,
    val triggerLatch: Boolean = true,
    val showRightStick: Boolean = true,
    val showStickClicks: Boolean = true,
    /** Alpha (0.30..1.00) when drawn in wide-screen translucent overlay mode. */
    val overlayOpacity: Float = DEFAULT_OVERLAY_OPACITY,
    /** Nintendo DS dual-screen mode (foldables/wide screens): controls on left/right wings, live WoW crossbar in bottom center. */
    val dsMode: Boolean = false,
    /** Fraction of bottom deck width left open in the center for WoW's Controller UI in DS mode (0.40..0.62). */
    val dsCenterWidth: Float = DEFAULT_DS_CENTER_WIDTH,
) {
    fun clamped() = copy(
        gameHeightFraction = gameHeightFraction.coerceIn(MIN_GAME_HEIGHT, MAX_GAME_HEIGHT),
        buttonScale = buttonScale.coerceIn(MIN_BUTTON_SCALE, MAX_BUTTON_SCALE),
        stickScale = stickScale.coerceIn(MIN_STICK_SCALE, MAX_STICK_SCALE),
        cameraSensitivity = cameraSensitivity.coerceIn(MIN_CAMERA_SENS, MAX_CAMERA_SENS),
        stickDeadzone = stickDeadzone.coerceIn(0f, MAX_DEADZONE),
        overlayOpacity = overlayOpacity.coerceIn(MIN_OVERLAY_OPACITY, 1f),
        dsCenterWidth = dsCenterWidth.coerceIn(MIN_DS_CENTER_WIDTH, MAX_DS_CENTER_WIDTH),
    )

    companion object {
        const val DEFAULT_GAME_HEIGHT = 0.48f
        const val MIN_GAME_HEIGHT = 0.35f
        const val MAX_GAME_HEIGHT = 0.60f

        const val MIN_BUTTON_SCALE = 0.75f
        const val MAX_BUTTON_SCALE = 1.35f

        const val MIN_STICK_SCALE = 0.75f
        const val MAX_STICK_SCALE = 1.40f

        const val MIN_CAMERA_SENS = 0.50f
        const val MAX_CAMERA_SENS = 2.00f

        const val DEFAULT_DEADZONE = 0.08f
        const val MAX_DEADZONE = 0.25f

        const val DEFAULT_OVERLAY_OPACITY = 0.78f
        const val MIN_OVERLAY_OPACITY = 0.30f

        const val DEFAULT_DS_CENTER_WIDTH = 0.56f
        const val MIN_DS_CENTER_WIDTH = 0.44f
        const val MAX_DS_CENTER_WIDTH = 0.68f
    }
}

object VirtualPadPrefs {
    private const val PREFS = "wow_settings"
    private const val K_ORIENTATION = "vpad_orientation"
    private const val K_WIDE_MODE = "vpad_wideMode"
    private const val K_STICK_LAYOUT = "vpad_stickLayout"
    private const val K_FOLLOW_HINGE = "vpad_followHinge"
    private const val K_GAME_HEIGHT = "vpad_gameHeight"
    private const val K_BUTTON_SCALE = "vpad_buttonScale"
    private const val K_STICK_SCALE = "vpad_stickScale"
    private const val K_CAMERA_SENS = "vpad_cameraSens"
    private const val K_DEADZONE = "vpad_deadzone"
    private const val K_TRIGGER_LATCH = "vpad_triggerLatch"
    private const val K_SHOW_RSTICK = "vpad_showRightStick"
    private const val K_SHOW_CLICKS = "vpad_showStickClicks"
    private const val K_OVERLAY_OPACITY = "vpad_overlayOpacity"
    private const val K_DS_MODE = "vpad_dsMode"
    private const val K_DS_CENTER_WIDTH = "vpad_dsCenterWidth"

    private fun prefs(context: Context) = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    fun load(context: Context): VirtualPadConfig {
        val p = prefs(context)
        val orientation = p.getString(K_ORIENTATION, null)?.let { k ->
            VirtualPadOrientation.entries.firstOrNull { it.key == k }
        } ?: VirtualPadOrientation.AUTO
        val wideMode = p.getString(K_WIDE_MODE, null)?.let { k ->
            VirtualPadWideMode.entries.firstOrNull { it.key == k }
        } ?: VirtualPadWideMode.SPLIT
        val stickLayout = p.getString(K_STICK_LAYOUT, null)?.let { k ->
            VirtualPadStickLayout.entries.firstOrNull { it.key == k }
        } ?: VirtualPadStickLayout.CLASSIC
        return VirtualPadConfig(
            orientation = orientation,
            wideMode = wideMode,
            stickLayout = stickLayout,
            followHinge = p.getBoolean(K_FOLLOW_HINGE, true),
            gameHeightFraction = p.getFloat(K_GAME_HEIGHT, VirtualPadConfig.DEFAULT_GAME_HEIGHT),
            buttonScale = p.getFloat(K_BUTTON_SCALE, 1f),
            stickScale = p.getFloat(K_STICK_SCALE, 1f),
            cameraSensitivity = p.getFloat(K_CAMERA_SENS, 1f),
            stickDeadzone = p.getFloat(K_DEADZONE, VirtualPadConfig.DEFAULT_DEADZONE),
            triggerLatch = p.getBoolean(K_TRIGGER_LATCH, true),
            showRightStick = p.getBoolean(K_SHOW_RSTICK, true),
            showStickClicks = p.getBoolean(K_SHOW_CLICKS, true),
            overlayOpacity = p.getFloat(K_OVERLAY_OPACITY, VirtualPadConfig.DEFAULT_OVERLAY_OPACITY),
            dsMode = p.getBoolean(K_DS_MODE, false),
            dsCenterWidth = p.getFloat(K_DS_CENTER_WIDTH, VirtualPadConfig.DEFAULT_DS_CENTER_WIDTH),
        ).clamped()
    }

    fun save(context: Context, config: VirtualPadConfig) {
        val c = config.clamped()
        prefs(context).edit()
            .putString(K_ORIENTATION, c.orientation.key)
            .putString(K_WIDE_MODE, c.wideMode.key)
            .putString(K_STICK_LAYOUT, c.stickLayout.key)
            .putBoolean(K_FOLLOW_HINGE, c.followHinge)
            .putFloat(K_GAME_HEIGHT, (c.gameHeightFraction * 100f).roundToInt() / 100f)
            .putFloat(K_BUTTON_SCALE, (c.buttonScale * 20f).roundToInt() / 20f)
            .putFloat(K_STICK_SCALE, (c.stickScale * 20f).roundToInt() / 20f)
            .putFloat(K_CAMERA_SENS, (c.cameraSensitivity * 20f).roundToInt() / 20f)
            .putFloat(K_DEADZONE, (c.stickDeadzone * 100f).roundToInt() / 100f)
            .putBoolean(K_TRIGGER_LATCH, c.triggerLatch)
            .putBoolean(K_SHOW_RSTICK, c.showRightStick)
            .putBoolean(K_SHOW_CLICKS, c.showStickClicks)
            .putFloat(K_OVERLAY_OPACITY, (c.overlayOpacity * 100f).roundToInt() / 100f)
            .putBoolean(K_DS_MODE, c.dsMode)
            .putFloat(K_DS_CENTER_WIDTH, (c.dsCenterWidth * 100f).roundToInt() / 100f)
            .apply()
        TouchSession.refresh()
    }

    fun reset(context: Context): VirtualPadConfig {
        val defaults = VirtualPadConfig()
        save(context, defaults)
        return defaults
    }
}
