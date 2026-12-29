package app.gamenative.wow.touch

import java.util.Locale
import android.content.Context
import android.view.InputDevice
import app.gamenative.wow.debug.DebugLog
import com.winlator.inputcontrols.ExternalController

/** The game surface the rects are fractions of. A letterboxed render size would skew them, so the addon keeps an 8-unit margin. */
/** [cutoutDp]: depth of the camera cutout from its screen edge, so the addon keeps side-edge frames clear of it.
 * [follows]: the game's screen changes with the phone's when it is folded (GameScreen). */
data class TouchScreen(val width: Int, val height: Int, val density: Float, val heightIn: Float, val cutoutDp: Float = 0f, val follows: Boolean = false, val safe: SafeArea = SafeArea())

/** A screen the game may change to while it runs, with its own touch [rects]. */
data class OtherScreen(val screen: TouchScreen, val rects: Map<String, List<Float>>)

/**
 * Everything Settings.lua carries. [values] holds the app's value for every APP and SHARED option (others are ignored), [at] the
 * SHARED change times, [defaults] app-computed defaults for ADDON options, [import] the one-time migration (null once the addon took it),
 * [cvarRestore] the player's own value of each CVar the app overrides (null = the client default), set back by the addon when the client closes.
 * [session] / [sessionAt] is the mode this launch starts in and its epoch (the same instant as [heartbeat]). The addon keeps a newer
 * in-game change across /reload; a newer epoch here wins, so the next launch trusts the app. Heartbeat refreshes do not move [sessionAt].
 */
data class AppSettingsFile(
    val stamp: Int,
    val touch: Boolean,
    val screen: TouchScreen,
    val keysStamp: Int = 0,
    val uiMode: UiMode = UiMode.AUTO,
    val at: Map<TouchOption, Long> = emptyMap(),
    val values: Map<TouchOption, Any> = emptyMap(),
    val defaults: Map<TouchOption, Any> = emptyMap(),
    val import: Map<TouchOption, Any>? = null,
    val keys: Map<String, Placed> = emptyMap(),
    val rects: Map<String, List<Float>> = emptyMap(),
    val cvarRestore: Map<String, String?> = emptyMap(),
    val heartbeat: Long = 0,
    val session: SessionMode = SessionMode.TOUCH,
    val sessionAt: Long = 0,
    val debug: Boolean = false,
    val others: List<OtherScreen> = emptyList(),
    val dsTop: Float = 0f,
    val dsCenter: Float = 0f,
)

/** Renders the addon's Settings.lua (v = 4, hub design 3.3) exactly as Core.lua reads it. Pure text, so it is unit tested without Android. */
object TouchSettingsLua {
    private val RECT_ORDER = listOf("stick", "mic", "latch")

    private fun read(context: Context, option: TouchOption): Any = if (option.default is Boolean) TouchSettings.bool(context, option) else TouchSettings.float(context, option)

    fun render(context: Context, touch: Boolean, screen: TouchScreen): String {
        val (addon, mine) = TouchOption.entries.partition { it.owner == TouchOwner.ADDON }
        val values = mine.associateWith { read(context, it) }
        val at = mine.filter { it.owner == TouchOwner.SHARED }.associateWith { TouchSettings.at(context, it) }
        // Until the addon confirms it, the player's old addon prefs ride along once so the hub starts from them.
        val import = if (TouchSettings.imported(context)) null else addon.filter { TouchSettings.isSet(context, it) }.associateWith { read(context, it) }.filter { (option, value) -> value != option.default }
        val lists = rectsOf(context, screen)
        val profile = TouchLayoutStore.profile()
        // Hidden keys too, so the addon's Edit Mode can show them again; a key switched off in the app is left out.
        val keys = runCatching { TouchLayoutStore.load(context, profile).elements.filter { it.id in TouchLayoutStore.SYNCED.values && TouchLayoutStore.enabled(context, it.id) } }.getOrNull() ?: emptyList()
        val beat = TouchHeartbeat.now()
        val pads = InputDevice.getDeviceIds().count { ExternalController.isGameController(InputDevice.getDevice(it)) }
        val uiMode = TouchSettings.uiMode(context)
        val vpadCfg = if (uiMode == UiMode.VIRTUAL_PAD) VirtualPadPrefs.load(context) else null
        val dsTop = if (vpadCfg != null && vpadCfg.dsMode) vpadCfg.gameHeightFraction else 0f
        val dsCenter = if (vpadCfg != null && vpadCfg.dsMode) vpadCfg.dsCenterWidth else 0f
        return render(
            AppSettingsFile(
                TouchSettings.stamp(context), touch, screen, TouchKeySync.applied(context, profile), uiMode,
                at = at, values = values, import = import, keys = keys.associateBy { it.id }, rects = lists,
                cvarRestore = if (touch) TouchCVars.originals(TouchCVars.load(context)) else emptyMap(),
                heartbeat = beat,
                session = sessionMode(uiMode, TouchSettings.bool(context, TouchOption.PAD_HANDOFF), pads),
                sessionAt = beat,
                debug = DebugLog.isEnabled(context),
                others = if (screen.follows) TouchScreens.others(context, screen).map { OtherScreen(it, rectsOf(context, it)) } else emptyList(),
                dsTop = dsTop,
                dsCenter = dsCenter,
            ),
        )
    }

    // A layout problem must never stop the settings from being written.
    private fun rectsOf(context: Context, screen: TouchScreen): Map<String, List<Float>> {
        val rects = runCatching { TouchLayoutStore.normalizedRects(context, screen.width, screen.height, screen.density, screen.safe) }.getOrNull() ?: emptyMap()
        return rects.mapValues { (_, r) -> listOf(r.left, r.top, r.right, r.bottom) }
    }

    fun render(file: AppSettingsFile): String = with(file) {
        val sb = StringBuilder()
        sb.appendLine("-- GENERATED by the ForeverGo app on every launch (TouchAddonInstaller). Do not edit: it is overwritten.")
        sb.appendLine("ForeverGoAppSettings = {")
        sb.appendLine("\tv = 4,")
        sb.appendLine("\tstamp = $stamp,")
        sb.appendLine("\theartbeat = $heartbeat,")
        sb.appendLine("\tsession = { v = \"${session.name.lowercase(Locale.US)}\", at = $sessionAt },")
        sb.appendLine("\ttouch = $touch,")
        if (debug) sb.appendLine("\tdebug = true,")
        sb.appendLine("\tkeysStamp = $keysStamp,")
        sb.appendLine("\tappValues = {")
        sb.appendLine("\t\ttouch = $touch,")
        sb.appendLine("\t\tuiMode = \"${uiMode.key}\",")
        if (dsTop > 0f) sb.appendLine("\t\tdsTop = ${num(dsTop)},")
        if (dsCenter > 0f) sb.appendLine("\t\tdsCenter = ${num(dsCenter)},")
        values.filterKeys { it.owner == TouchOwner.APP }.forEach { (option, value) -> sb.appendLine("\t\t${option.key} = ${lua(value)},") }
        sb.appendLine("\t},")
        sb.appendLine("\tshared = {")
        values.filterKeys { it.owner == TouchOwner.SHARED }.forEach { (option, value) -> sb.appendLine("\t\t${option.key} = { v = ${lua(value)}, at = ${at[option] ?: 0} },") }
        sb.appendLine("\t},")
        table(sb, "defaults", defaults.filterKeys { it.owner == TouchOwner.ADDON })
        import?.let { table(sb, "import", it.filterKeys { option -> option.owner == TouchOwner.ADDON }) }
        sb.appendLine("\tscreen = { w = ${screen.width}, h = ${screen.height}, density = ${num(screen.density)}, heightIn = ${num(screen.heightIn)}, cutout = ${num(screen.cutoutDp)}${if (screen.follows) ", follows = true" else ""} },")
        sb.appendLine("\trects = {")
        RECT_ORDER.forEach { id -> rects[id]?.let { sb.appendLine("\t\t$id = ${rect(it)},") } }
        sb.appendLine("\t},")
        sb.appendLine("\tkeys = {")
        TouchLayoutStore.SYNCED.forEach { (name, id) ->
            val parts = listOfNotNull(rects[id]?.let { "rect = ${rect(it)}" }, "key = \"$name\"", keys[id]?.let { place(it, screen) })
            if (rects[id] != null || keys[id] != null) sb.appendLine(parts.joinToString(", ", "\t\t{ ", " },"))
        }
        sb.appendLine("\t},")
        others.takeIf { it.isNotEmpty() }?.let { list ->
            sb.appendLine("\tscreens = {")
            list.forEach { sb.appendLine("\t\t{ ${other(it, "stick" in keys)} },") }
            sb.appendLine("\t},")
        }
        sb.appendLine("\tcvarRestore = {")
        cvarRestore.forEach { (name, value) -> sb.appendLine("\t\t$name = ${value?.let(::str) ?: "false"},") }
        sb.appendLine("\t},")
        sb.appendLine("}")
        sb.toString()
    }

    /** Everything Settings.lua says about a screen but the keys' places, which are the same on all: only the stick zone's size is not. */
    private fun other(o: OtherScreen, stick: Boolean): String = with(o.screen) {
        val rects = RECT_ORDER.mapNotNull { id -> o.rects[id]?.let { "$id = ${rect(it)}" } }.joinToString(", ")
        val (w, h) = TouchLayoutStore.sizePx("stick", 1f, width.toFloat(), height.toFloat(), density)
        val size = if (stick) ", stick = { size = ${num(w / density)}, height = ${num(h / density)} }" else ""
        "w = $width, h = $height, density = ${num(density)}, heightIn = ${num(heightIn)}, cutout = ${num(cutoutDp)}, rects = { $rects }$size"
    }

    private fun table(sb: StringBuilder, name: String, values: Map<TouchOption, Any>) {
        sb.appendLine("\t$name = {")
        values.forEach { (option, value) -> sb.appendLine("\t\t${option.key} = ${lua(value)},") }
        sb.appendLine("\t},")
    }

    private fun lua(value: Any) = if (value is Boolean) value.toString() else num((value as Number).toFloat())

    /**
     * The key's own place for the addon's Edit Mode, in ns.Element terms (TouchKeySync.addonY flips a middle-row y). size is the
     * base width in dp; the stick zone, a share of the screen and not square, also sends its base height.
     */
    private fun place(p: Placed, screen: TouchScreen): String {
        val (w, h) = TouchLayoutStore.sizePx(p.id, 1f, screen.width.toFloat(), screen.height.toFloat(), screen.density).let { (w, h) -> w / screen.density to h / screen.density }
        val range = TouchLayoutStore.scaleRange(p.id)
        val y = TouchKeySync.addonY(p.anchor, p.yDp)
        val height = if (num(h) != num(w)) ", height = ${num(h)}" else ""
        return "point = \"${p.anchor.name}\", x = ${num(p.xDp)}, y = ${num(y)}, scale = ${num(p.scale)}, size = ${num(w)}$height, " +
            "minScale = ${num(range.start)}, maxScale = ${num(range.endInclusive)}, visible = ${p.visible}"
    }

    private fun str(v: String) = "\"" + v.replace("\\", "\\\\").replace("\"", "\\\"") + "\""

    private fun rect(r: List<Float>) = r.joinToString(", ", "{ ", " }") { num(it) }

    private fun num(v: Float) = String.format(Locale.US, "%.3f", v).trimEnd('0').trimEnd('.').ifEmpty { "0" }
}
