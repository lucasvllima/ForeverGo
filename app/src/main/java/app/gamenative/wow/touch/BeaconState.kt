package app.gamenative.wow.touch

/** The beacon payload (cells 4-28 as bits 0-24). */
@JvmInline
value class BeaconState(val bits: Int) {
    private fun bit(i: Int) = bits shr i and 1 == 1

    val session get() = bit(0)
    /** A docked window, or the ForeverGo settings hub: the stick hides under it and a finger in it is UI. */
    val window get() = bit(1) || hub
    val uiHover get() = bit(2)
    val typing get() = bit(3)
    val edit get() = bit(4)
    val padUi get() = bit(5)
    val combat get() = bit(6)
    val lowHp get() = bit(7)
    /** UI state: the game lists no gamepad (bit 8, once spell targeting, never sent). */
    val noPad get() = bit(8)
    val cursorItem get() = bit(9)
    val dockRight get() = (10..15).fold(0) { acc, i -> acc shl 1 or (bits shr i and 1) } / 63f
    val alert get() = bit(16)
    val interact get() = bit(19)
    val kind get() = (bits shr 17 and 1 shl 1) or (bits shr 18 and 1)
    val hub get() = bit(20)
    val dirty get() = bit(21)
    val press get() = bit(22)
    val error get() = bit(23)
    /** The addon's mode changed since its UI load (ForeverGo_Touch vs ForeverGo_Controller), or its voice button Edit Mode saved: reload. */
    val reload get() = bit(24)
}

object BeaconCodec {
    const val CELLS = 31
    const val CELL_PX = 4
    const val PAYLOAD = 25
    private const val FIRST = 4
    private const val PARITY = 29
    private const val END = 30
    private val SYNC = booleanArrayOf(true, false, true, true)

    /** 31 cells -> payload bits (cell 4 = bit 0), or null on a bad sync, parity or end cell. */
    fun decode(cells: BooleanArray): Int? {
        if (cells.size != CELLS) return null
        if (SYNC.indices.any { cells[it] != SYNC[it] }) return null
        if (!cells[END]) return null

        var bits = 0
        var ones = 0
        for (i in 0 until PAYLOAD) {
            if (!cells[FIRST + i]) continue
            bits = bits or (1 shl i)
            ones++
        }
        if ((ones % 2 == 1) != cells[PARITY]) return null

        return bits
    }
}

/**
 * Shared v2 rect: keyboard focus takes precedence over the live Use button. [grid]: the addon's grid is active, not the wheel.
 * [places] comes along only while the addon sends it (and unusable places read as null).
 */
data class BeaconUi(val movie: Boolean, val edit: Box?, val use: Box? = null, val grid: Boolean = false, val places: GridLayout? = null) {
    data class Box(val left: Float, val top: Float, val right: Float, val bottom: Float)

    companion object {
        private const val PLACES_AT = 9

        fun of(bytes: ByteArray): BeaconUi {
            fun u16(at: Int) = ((bytes[at].toInt() and 255) shl 8 or (bytes[at + 1].toInt() and 255)) / 65535f
            val flags = bytes[0].toInt()
            val rect = if (flags and 6 != 0) Box(u16(1), u16(3), u16(5), u16(7)) else null
            val use = rect?.takeIf { flags and 6 == 4 && it.left < it.right && it.top < it.bottom }
            val grid = flags and 8 != 0
            val places = if (grid && bytes.size > PLACES_AT) GridLayout.of(bytes.copyOfRange(PLACES_AT, bytes.size)) else null
            return BeaconUi(flags and 1 != 0, if (flags and 2 != 0) rect else null, use, grid, places)
        }
    }
}

/**
 * Strip v2 (Beacon.lua): 48 cells after the v1 cells, 3 bits each (red, green, blue on or off), most significant bit first.
 * Frame bytes: 'G', version 2, seq, chunk index * 16 + count, 12 payload bytes, Fletcher-16 over those 16 (sum2, sum1).
 */
object BeaconV2 {
    const val FIRST_CELL = BeaconCodec.CELLS
    const val CELLS = 48
    const val CHUNK = 12
    private const val BYTES = 18
    private const val SUMMED = 16
    private const val MAGIC = 0x47
    private const val VERSION = 2

    class Frame(val seq: Int, val index: Int, val count: Int, val payload: ByteArray)

    /** Cell values (red * 4 + green * 2 + blue) -> frame, or null on a bad magic, version, chunk header or checksum. [swapped] reads BGR cells. */
    fun decode(cells: IntArray, swapped: Boolean = false): Frame? {
        if (cells.size != CELLS) return null
        val bytes = IntArray(BYTES)
        for (bit in 0 until BYTES * 8) {
            val raw = cells[bit / 3]
            val cell = if (swapped) (raw and 1 shl 2) or (raw and 2) or (raw shr 2 and 1) else raw
            bytes[bit / 8] = bytes[bit / 8] shl 1 or (cell shr (2 - bit % 3) and 1)
        }
        if (bytes[0] != MAGIC || bytes[1] != VERSION) return null

        var (a, b) = 0 to 0
        for (n in 0 until SUMMED) {
            a = (a + bytes[n]) % 255
            b = (b + a) % 255
        }
        val (index, count) = (bytes[3] shr 4) to (bytes[3] and 15)
        if (bytes[16] != b || bytes[17] != a || count == 0 || index >= count) return null

        return Frame(bytes[2], index, count, ByteArray(CHUNK) { bytes[4 + it].toByte() })
    }

    /** Collects one seq's chunks and returns the whole message once, when its last missing chunk arrives. */
    class Assembler {
        private var seq = -1
        private var parts = arrayOfNulls<ByteArray>(0)
        private var done = false

        fun add(frame: Frame): ByteArray? {
            if (frame.seq != seq || frame.count != parts.size) {
                seq = frame.seq
                parts = arrayOfNulls(frame.count)
                done = false
            }
            if (done) return null
            parts[frame.index] = frame.payload
            if (parts.any { it == null }) return null

            done = true
            return ByteArray(parts.size * CHUNK).also { out -> parts.forEachIndexed { i, part -> part!!.copyInto(out, i * CHUNK) } }
        }

        fun reset() {
            seq = -1
            parts = arrayOfNulls(0)
            done = false
        }
    }
}
