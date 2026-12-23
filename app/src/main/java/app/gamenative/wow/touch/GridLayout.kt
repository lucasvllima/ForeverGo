package app.gamenative.wow.touch

import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.RectF

/** One control's place on the addon's button grid, as fractions of the game's screen. [box] is null while the control is hidden. */
data class GridPlace(val box: BeaconUi.Box?, val square: Boolean)

/**
 * The places the addon's grid gives the app's controls, by control id. [hex] is the message they came in, which is also how they
 * are saved. [gap]: dp between two buttons. [opacity]: percent. A control the addon leaves out is not on the grid.
 */
data class GridLayout(val hex: String, val gap: Int, val opacity: Int, val places: Map<String, GridPlace>) {
    override fun toString() = "grid ${places.size} gap $gap opacity $opacity ${hex.hashCode()}"

    companion object {
        val LATCHES = listOf("latch:SHIFT", "latch:CTRL", "latch:ALT")
        // In the order of APP_CONTROLS in Beacon.lua.
        private val IDS = listOf("stick", "key:JUMP", "key:CHAT") + LATCHES + "mic"
        private const val HEAD = 3
        private const val ITEM = 9
        private const val SQUARE = 8
        private const val HIDDEN = 16
        // Two 16-bit roundings and the addon's own arithmetic.
        private const val EDGE = 1.0002f

        /** count, gap, opacity, then id + flags, x, y, w, h (16 bit each) per control; null when anything in it is unusable. */
        fun of(bytes: ByteArray): GridLayout? {
            fun u8(at: Int) = bytes[at].toInt() and 255
            fun u16(at: Int) = (u8(at) shl 8 or u8(at + 1)) / 65535f
            if (bytes.size < HEAD) return null
            val (count, end) = u8(0) to HEAD + u8(0) * ITEM
            if (count == 0 || bytes.size < end) return null

            val places = mutableMapOf<String, GridPlace>()
            for (at in HEAD until end step ITEM) {
                val code = u8(at)
                val id = IDS.getOrNull(code and 7) ?: return null
                if (code >= 2 * HIDDEN || id in places) return null
                val (x, y, w, h) = List(4) { u16(at + 1 + 2 * it) }
                val hidden = code and HIDDEN != 0
                if (!hidden && (w == 0f || h == 0f || x + w > EDGE || y + h > EDGE)) return null
                places[id] = GridPlace(if (hidden) null else BeaconUi.Box(x, y, x + w, y + h), code and SQUARE != 0)
            }

            return GridLayout(bytes.take(end).joinToString("") { "%02x".format(it) }, u8(1).takeIf { it in 0..12 } ?: 3, u8(2).takeIf { it in 20..100 } ?: 100, places)
        }

        fun ofHex(hex: String) = runCatching { of(hex.chunked(2).map { it.toInt(16).toByte() }.toByteArray()) }.getOrNull()
    }
}

/** How a control is drawn on the grid. The touch area is always its whole place. */
data class GridLook(val square: Boolean, val gapPx: Float, val alpha: Float) {
    /** [into] = a [width] x [height] place less half the gap on every side, at most a fifth of the shorter side. */
    fun face(width: Int, height: Int, into: RectF) {
        val inset = minOf(gapPx / 2, minOf(width, height) * 0.2f)
        into.set(inset, inset, width - inset, height - inset)
    }
}

/** A control the grid can place. [look] is null with the wheel, which draws as it always did. */
interface GridControl {
    var look: GridLook?
}

/** A square with softly rounded corners that fills [rect], or the circle in its middle. */
internal fun Canvas.drawFace(rect: RectF, square: Boolean, paint: Paint) {
    val side = minOf(rect.width(), rect.height())
    if (square) drawRoundRect(rect, side * 0.12f, side * 0.12f, paint) else drawCircle(rect.centerX(), rect.centerY(), side / 2, paint)
}
