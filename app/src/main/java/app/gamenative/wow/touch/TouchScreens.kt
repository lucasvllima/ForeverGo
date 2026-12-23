package app.gamenative.wow.touch

import android.content.Context
import kotlin.math.abs
import org.json.JSONArray
import org.json.JSONObject

/**
 * The screens of a phone that folds, as the game saw them. Android only tells the measures of the one in use, so each is remembered:
 * Settings.lua then carries the other one too and the addon changes over by itself. Only the first fold ever needs a UI reload.
 */
object TouchScreens {
    private const val PREFS = "wow_settings"
    private const val KEY = "touch_screens"
    private const val MAX = 3
    private const val SAME_SHAPE = 0.08f

    /** Remembers [current] and gives the others, the latest first. */
    fun others(context: Context, current: TouchScreen): List<TouchScreen> {
        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val others = merge(prefs.getString(KEY, null)?.let(::fromJson).orEmpty(), current)
        prefs.edit().putString(KEY, toJson(listOf(current) + others)).apply()
        return others
    }

    /** [known] without the ones of [current]'s shape: the addon tells screens apart by shape, and a changed display size replaces its old entry. */
    fun merge(known: List<TouchScreen>, current: TouchScreen) = known.filterNot { sameShape(it, current) }.take(MAX - 1)

    private fun sameShape(a: TouchScreen, b: TouchScreen) = abs(a.width.toFloat() / a.height / (b.width.toFloat() / b.height) - 1) < SAME_SHAPE

    fun toJson(screens: List<TouchScreen>) = JSONArray().apply {
        screens.forEach { s ->
            put(JSONObject().put("w", s.width).put("h", s.height).put("density", s.density.toDouble()).put("heightIn", s.heightIn.toDouble())
                .put("cutout", s.cutoutDp.toDouble()).put("side", s.safe.side.toDouble()).put("corner", s.safe.corner.toDouble()))
        }
    }.toString()

    fun fromJson(text: String): List<TouchScreen> = runCatching {
        val array = JSONArray(text)
        (0 until array.length()).map { array.getJSONObject(it) }.map { o ->
            fun num(key: String) = o.getDouble(key).toFloat()
            TouchScreen(o.getInt("w"), o.getInt("h"), num("density"), num("heightIn"), num("cutout"), true, SafeArea(num("side"), num("corner")))
        }.filter { it.width > 0 && it.height > 0 && it.density > 0 }
    }.getOrDefault(emptyList())
}
