package app.gamenative.wow.touch

import android.content.Context
import android.graphics.RectF
import android.hardware.display.DisplayManager
import android.os.Build
import android.view.Display
import android.view.RoundedCorner
import app.gamenative.wow.product.GameAccounts
import org.json.JSONArray
import org.json.JSONObject
import kotlin.math.sqrt

enum class Anchor { TOPLEFT, TOP, TOPRIGHT, LEFT, CENTER, RIGHT, BOTTOMLEFT, BOTTOM, BOTTOMRIGHT }

/** x, y: dp from the anchor point toward the screen centre. id: stick, mic, latch, key:JUMP or key:USE. */
data class Placed(val id: String, val anchor: Anchor, val xDp: Float, val yDp: Float, val scale: Float = 1f, val visible: Boolean = true)

/** The display's unsafe margins in px: [side] is the cutout depth, kept clear at both side edges (landscape either way round). */
data class SafeArea(val side: Float = 0f, val corner: Float = 0f)

data class TouchLayout(val v: Int = 2, val elements: List<Placed>)

/** The Android-owned controls of the thin overlay. Everything else is an addon frame and the app never knows where it is. */
object TouchLayoutStore {
    private const val PREFS = "wow_settings"
    // v10: Lasthavens wheel (main centre 91 / 105 dp); older saved layouts are dropped.
    private const val KEY_PREFIX = "touch_layout_v10_"
    // TouchSettings keeps its stamp key private; a saved layout must bump the same stamp.
    private const val KEY_STAMP = "touch_stamp"
    // Set once a profile's Jump and mic went back to their linked defaults (relink).
    private const val KEY_RELINKED = "touch_keys_relinked_"
    // The addon's button grid: its last places, and whether it was active. The wheel's places stay under KEY_PREFIX.
    private const val KEY_GRID = "touch_grid_v1_"
    private const val KEY_GRID_ON = "touch_grid_on_"
    private val LINKED = setOf("key:JUMP", "mic")

    const val LATCH_W_DP = 30f
    const val LATCH_H_DP = 114f
    // The addon reserves 262 dp from the right edge for the wheel and the quick buttons.
    private const val KEYS_RIGHT_DP = 266f

    val KEY_IDS = KeyButton.entries.map { "key:${it.id}" }
    /** Controls the addon's Edit Mode moves and resizes, by the addon's key name; TouchKeySync brings their moves back. */
    val SYNCED = KeyButton.entries.associate { it.id to "key:${it.id}" } + ("MIC" to "mic") + ("STICK" to "stick") + ("LATCH" to "latch")
    val OPTIONS = mapOf("stick" to TouchOption.STICK, "mic" to TouchOption.MIC, "latch" to TouchOption.MOD_LATCH) + GridLayout.LATCHES.associateWith { TouchOption.MOD_LATCH } + KEY_IDS.associateWith { TouchOption.KEY_BUTTONS }

    fun option(id: String) = OPTIONS[id]

    fun scaleRange(id: String) = when {
        id == "stick" -> 0.5f..1.5f
        id == "key:USE" -> 1f..2.2f
        id in KEY_IDS -> 0.7f..1.2f
        else -> 0.5f..2f
    }

    fun defaults() = TouchLayout(elements = listOf(
        Placed("stick", Anchor.BOTTOMLEFT, 0f, 0f),
        Placed("mic", Anchor.BOTTOMLEFT, 192f, 10f),
        // Chat: 30 dp, centred 8 dp above the 26 dp mic (centre x 205 dp).
        Placed("key:CHAT", Anchor.BOTTOMLEFT, 190f, 44f),
        // Shift, Ctrl, Alt stacked in the bottom-left corner, left of the stick ring.
        Placed("latch", Anchor.BOTTOMLEFT, 3f, 8f),
        // Jump: 42 dp, centred under the lower end of the wheel arc (centre 189.5 / 43 dp from the bottom-right corner).
        Placed("key:JUMP", Anchor.BOTTOMRIGHT, 168.5f, 22f),
        // Use: centred on the 64 dp main button (centre 91 / 105 dp); 38 dp key x 1.68.
        Placed("key:USE", Anchor.BOTTOMRIGHT, 59f, 73f, scale = 1.68f),
    ))

    private fun prefs(context: Context) = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    fun load(context: Context, profile: String): TouchLayout {
        val prefs = prefs(context)
        val layout = prefs.getString(KEY_PREFIX + profile, null)?.let(::fromJson) ?: return defaults()
        if (prefs.getBoolean(KEY_RELINKED + profile, false)) return layout

        return relink(layout).also { save(context, profile, it, bumpStamp = false); prefs.edit().putBoolean(KEY_RELINKED + profile, true).apply() }
    }

    /**
     * [layout] with Jump and the mic back on their default spots, scale and visibility kept. The addon places both from the wheel;
     * spots saved before that link left the touch rects off the icons (S26 .45: Jump 196.2 / 29 under an icon at 168.5 / 22).
     */
    fun relink(layout: TouchLayout): TouchLayout {
        val home = defaults().elements.filter { it.id in LINKED }.associateBy { it.id }
        return layout.copy(elements = layout.elements.map { p -> home[p.id]?.copy(scale = p.scale, visible = p.visible) ?: p })
    }

    /** [bumpStamp] false keeps the addon's in-game overrides (a key move that came from the addon itself). */
    fun save(context: Context, profile: String, layout: TouchLayout, bumpStamp: Boolean = true) {
        val prefs = prefs(context)
        val editor = prefs.edit().putString(KEY_PREFIX + profile, toJson(layout))
        if (bumpStamp) editor.putInt(KEY_STAMP, prefs.getInt(KEY_STAMP, 0) + 1)
        editor.apply()
    }

    /** The grid's last places, or null while the wheel is active. */
    fun grid(context: Context, profile: String) = if (prefs(context).getBoolean(KEY_GRID_ON + profile, false)) lastGrid(context, profile) else null

    /** The grid's last places, active or not. */
    fun lastGrid(context: Context, profile: String) = prefs(context).getString(KEY_GRID + profile, null)?.let(GridLayout::ofHex)

    /** Null [places] keeps the saved ones. */
    fun saveGrid(context: Context, profile: String, on: Boolean, places: GridLayout?) {
        val editor = prefs(context).edit().putBoolean(KEY_GRID_ON + profile, on)
        if (places != null) editor.putString(KEY_GRID + profile, places.hex)
        editor.apply()
    }

    fun profile() = GameAccounts.chosen ?: "default"

    fun enabled(context: Context, id: String) = option(id)?.let { TouchSettings.bool(context, it) } ?: false

    fun scaleOf(context: Context, id: String) = load(context, profile()).elements.firstOrNull { it.id == id }?.scale ?: 1f

    fun setScale(context: Context, id: String, scale: Float) {
        val layout = load(context, profile())
        save(context, profile(), layout.copy(elements = layout.elements.map { if (it.id == id) it.copy(scale = scale.coerceIn(scaleRange(id))) else it }))
    }

    /** Fractions of the game surface for every shown, switched-on control. */
    fun normalizedRects(context: Context, widthPx: Int, heightPx: Int, density: Float): Map<String, RectF> {
        val (w, h) = widthPx.toFloat() to heightPx.toFloat()
        val safe = safeArea(context)
        return load(context, profile()).elements.filter { it.visible && enabled(context, it.id) }.associate { p ->
            val (left, top, right, bottom) = bounds(p, w, h, density, safe)
            p.id to RectF(left / w, top / h, right / w, bottom / h)
        }
    }

    /** Design size in dp at scale 1 of every element but the stick, whose zone is a share of the screen. */
    fun sizeDp(id: String) = when (id) {
        "mic" -> 2 * TouchSpec.MIC_R_DP to 2 * TouchSpec.MIC_R_DP
        "latch" -> LATCH_W_DP to LATCH_H_DP
        "key:JUMP" -> 42f to 42f
        "key:CHAT" -> 30f to 30f
        else -> 2 * TouchSpec.KEY_BTN_R_DP to 2 * TouchSpec.KEY_BTN_R_DP
    }

    /** Element size in px; the stick zone is a share of the screen, everything else a dp design size. */
    fun sizePx(id: String, scale: Float, w: Float, h: Float, density: Float): Pair<Float, Float> {
        if (id == "stick") return minOf(w, w * TouchSpec.STICK_ZONE_W_FRAC * scale) to minOf(h, h * TouchSpec.STICK_ZONE_H_FRAC * scale)
        val (wDp, hDp) = sizeDp(id)
        return minOf(w, wDp * scale * density) to minOf(h, hDp * scale * density)
    }

    private fun col(anchor: Anchor) = anchor.ordinal % 3
    private fun row(anchor: Anchor) = anchor.ordinal / 3
    // Offsets point toward the centre: away from a right/bottom edge, rightward/downward from a left/top edge or the middle.
    private fun sign(i: Int) = if (i == 2) -1f else 1f

    /** Still where the defaults put it: moved in Edit Mode means any other anchor or offset. */
    fun atDefault(p: Placed) = defaults().elements.any { it.id == p.id && it.anchor == p.anchor && it.xDp == p.xDp && it.yDp == p.yDp }

    /**
     * left, top, right, bottom in px, clamped fully on screen and inside the [safe] area. A control moved in Edit Mode keeps its
     * place over the camera cutout (the player put it there, 2026-12-11); only the rounded corners still apply to it.
     */
    fun bounds(p: Placed, w: Float, h: Float, density: Float, safe: SafeArea = SafeArea()): FloatArray {
        val (ew, eh) = sizePx(p.id, p.scale, w, h, density)
        val (c, r) = col(p.anchor) to row(p.anchor)
        val left = (c * (w - ew) / 2 + sign(c) * p.xDp * density).coerceIn(0f, w - ew)
        val top = (r * (h - eh) / 2 + sign(r) * p.yDp * density).coerceIn(0f, h - eh)
        return safePlace(floatArrayOf(left, top, left + ew, top + eh), w, h, if (atDefault(p)) safe else safe.copy(side = 0f))
    }

    /** The saved place for a control whose top-left is at ([left], [top]) px: the inverse of [bounds] before its clamps. */
    fun placeAt(p: Placed, left: Float, top: Float, w: Float, h: Float, density: Float): Placed {
        val (ew, eh) = sizePx(p.id, p.scale, w, h, density)
        val (c, r) = col(p.anchor) to row(p.anchor)
        return p.copy(xDp = (left - c * (w - ew) / 2) / (sign(c) * density), yDp = (top - r * (h - eh) / 2) / (sign(r) * density))
    }

    /**
     * [rect] (l, t, r, b) moved the least way that keeps it off the cutout band at both side edges and inside the display's rounded
     * corners: a rect corner in a corner's r x r square must lie on or inside its arc. Pure, unit tested.
     */
    fun safePlace(rect: FloatArray, w: Float, h: Float, safe: SafeArea): FloatArray {
        val (side, cr) = safe
        val (ew, eh) = rect[2] - rect[0] to rect[3] - rect[1]
        var left = rect[0].coerceIn(side, maxOf(side, w - side - ew))
        var top = rect[1]
        val (onLeft, onTop) = (left <= w - left - ew) to (top <= h - top - eh)
        val (dx, dy) = (if (onLeft) left else w - left - ew) to (if (onTop) top else h - top - eh)
        if (dx < cr && dy < cr && (cr - dx) * (cr - dx) + (cr - dy) * (cr - dy) > cr * cr) {
            fun need(d: Float) = cr - sqrt(cr * cr - (cr - d) * (cr - d))
            val (needX, needY) = need(dy) to need(dx)
            if (needX - dx <= needY - dy) left = if (onLeft) needX else w - ew - needX
            else top = if (onTop) needY else h - eh - needY
        }
        return floatArrayOf(left, top, left + ew, top + eh)
    }

    fun safeArea(context: Context): SafeArea {
        val cutout = TouchAddonInstaller.cutoutPx(context).toFloat()
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return SafeArea(cutout)

        val display = context.getSystemService(DisplayManager::class.java)?.getDisplay(Display.DEFAULT_DISPLAY) ?: return SafeArea(cutout)
        val corners = listOf(RoundedCorner.POSITION_TOP_LEFT, RoundedCorner.POSITION_TOP_RIGHT, RoundedCorner.POSITION_BOTTOM_LEFT, RoundedCorner.POSITION_BOTTOM_RIGHT)
        return SafeArea(cutout, corners.maxOf { display.getRoundedCorner(it)?.radius ?: 0 }.toFloat())
    }

    fun toJson(layout: TouchLayout): String {
        val elements = JSONArray()
        layout.elements.forEach { p -> elements.put(JSONObject().put("id", p.id).put("anchor", p.anchor.name).put("x", p.xDp.toDouble()).put("y", p.yDp.toDouble()).put("scale", p.scale.toDouble()).put("visible", p.visible)) }
        return JSONObject().put("v", layout.v).put("elements", elements).toString()
    }

    /** null on bad JSON. Ids that are no longer controls (wheel, topRow, free:n, ...) are dropped; missing default elements come back in their default place. */
    fun fromJson(json: String): TouchLayout? = runCatching {
        val root = JSONObject(json)
        val array = root.getJSONArray("elements")
        val known = defaults().elements.map { it.id }.toSet()
        val saved = (0 until array.length()).map { array.getJSONObject(it) }.filter { it.getString("id") in known }.map { o ->
            val id = o.getString("id")
            Placed(id, Anchor.valueOf(o.getString("anchor")), o.getDouble("x").toFloat(), o.getDouble("y").toFloat(), o.optDouble("scale", 1.0).toFloat().coerceIn(scaleRange(id)), o.optBoolean("visible", true))
        }
        val ids = saved.map { it.id }.toSet()
        TouchLayout(root.optInt("v", 1), defaults().elements.filter { it.id !in ids } + saved)
    }.getOrNull()
}
