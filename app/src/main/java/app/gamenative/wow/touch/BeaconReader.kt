package app.gamenative.wow.touch

import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.util.Log
import app.gamenative.wow.debug.DebugMark
import app.gamenative.wow.debug.DebugStrip
import app.gamenative.wow.debug.DebugTimeline
import app.gamenative.wow.debug.FrameLog
import java.nio.ByteBuffer
import java.nio.ByteOrder

/**
 * Reads the addon beacon (iteration2 4.6) from every presented game frame on the X thread
 * (VulkanRenderer hook) and hands each debounced change to [TouchSession.onBeacon] on main.
 */
object BeaconReader {
    private const val TAG = "BeaconReader"
    private const val STALE_MS = 1500L
    private const val STALE_POLL_MS = 500L
    private const val SAME_SAMPLES = 2
    private const val ROW_FROM_BOTTOM = 3
    private const val WHITE_SUM = 384
    private const val CHANNEL_ON = 127

    // Never a valid value: cell masks use 31 bits, payloads 25.
    internal const val NONE = -1

    /** uptimeMillis of the last valid sample, changed or not. TouchSession.beaconAt only moves on a change. */
    @Volatile var sampleAt = 0L
        private set

    @Volatile private var screenWidth = 0
    @Volatile private var pending = NONE
    private var seenRaw = NONE
    private var seenBits = NONE
    private var candidate = NONE
    private var same = 0
    private var emitted = NONE
    private var logged = false
    private var warned = false

    // Strip v2 (BeaconV2): the cells last read, the frame they hold, and the last message handed to main.
    private val stripCells = IntArray(BeaconV2.CELLS) { NONE }
    private var stripFrame: BeaconV2.Frame? = null
    private val assembler = BeaconV2.Assembler()
    private var uiAt = 0L
    private var uiEmitted: BeaconUi? = null
    @Volatile private var pendingUi: BeaconUi? = null
    private var menuTaps = NONE
    private var menuDue = false

    private val main by lazy { Handler(Looper.getMainLooper()) }

    private val deliver = Runnable {
        if (screenWidth == 0) return@Runnable
        val bits = pending
        Log.d(TAG, "bits=${if (bits == NONE) "null" else Integer.toHexString(bits)}")
        TouchSession.onBeacon(if (bits == NONE) null else bits)
    }

    private val deliverUi = Runnable {
        if (screenWidth == 0) return@Runnable
        val ui = pendingUi
        Log.d(TAG, "ui=$ui")
        TouchSession.onBeaconUi(ui)
    }

    private val openMenu = Runnable { if (screenWidth != 0) WowTouchLayer.quickOptions() }

    private val staleCheck: Runnable = Runnable {
        if (screenWidth == 0) return@Runnable
        val now = SystemClock.uptimeMillis()
        if (expire(now)) deliver.run()
        if (expireUi(now)) deliverUi.run()
        main.postDelayed(staleCheck, STALE_POLL_MS)
    }

    /** Main thread. [xScreenWidth] = X screen width in px; narrower windows (popups, tooltips) are skipped. */
    fun arm(xScreenWidth: Int) {
        reset()
        screenWidth = xScreenWidth
        main.removeCallbacks(staleCheck)
        main.postDelayed(staleCheck, STALE_POLL_MS)
    }

    /** Main thread. The game's screen got another size. */
    fun resized(xScreenWidth: Int) {
        if (screenWidth != 0) screenWidth = xScreenWidth
    }

    fun disarm() {
        screenWidth = 0
        main.removeCallbacks(staleCheck)
        main.removeCallbacks(deliver)
        main.removeCallbacks(deliverUi)
        main.removeCallbacks(openMenu)
    }

    /** X thread, inside the pixmap render lock. Must stay cheap and must never throw. */
    @JvmStatic
    fun onFrame(data: ByteBuffer?, stride: Short, width: Short, height: Short) {
        val screen = screenWidth
        if (screen == 0 || width < screen / 2) return
        if (DebugTimeline.on) debug(data, stride.toInt(), width.toInt(), height.toInt())
        if (data == null) return

        try {
            val raw = raw(data, stride.toInt(), width.toInt(), height.toInt())
            if (!logged) {
                logged = true
                Log.i(TAG, "first frame ${width}x$height stride=$stride order=${data.order()} cap=${data.capacity()} raw=${Integer.toBinaryString(raw)}")
            }
            val now = SystemClock.uptimeMillis()
            if (step(raw, now)) main.post(deliver)
            val read = readStrip(data, stride.toInt(), width.toInt(), height.toInt())
            if (read != NONE && stripStep(read == 1, now)) main.post(deliverUi)
            if (takeMenuTap()) main.post(openMenu)
        } catch (e: Exception) {
            // Stale check turns a reader that keeps failing into beacon = null.
            if (!warned) Log.w(TAG, "beacon read failed", e)
            warned = true
        }
    }

    private fun debug(data: ByteBuffer?, stride: Int, width: Int, height: Int) {
        runCatching {
            FrameLog.onFrame(data, stride, width, height)
            if (data == null) return
            DebugStrip.onFrame(data, stride, width, height)
            DebugMark.onFrame(data, stride, width, height)
        }
    }

    /** Payload of a frame per 4.6, or null when it holds no valid beacon. */
    fun sample(data: ByteBuffer, stride: Int, width: Int, height: Int): Int? = decode(raw(data, stride, width, height))

    /**
     * Cell i = buffer pixel (4i + 2, height - 3): white when the three colour bytes sum > 384, so RGBA and BGRA read the same.
     * Rows run top-down, `stride` is in pixels (AHardwareBuffer_Desc.stride), 4 bytes per pixel. Absolute reads only.
     */
    internal fun raw(data: ByteBuffer, stride: Int, width: Int, height: Int): Int {
        val pitch = if (stride > 0) stride else width
        val base = (height - ROW_FROM_BOTTOM) * pitch * 4
        val lastX = BeaconCodec.CELL_PX * (BeaconCodec.CELLS - 1) + BeaconCodec.CELL_PX / 2
        if (base < 0 || width < BeaconCodec.CELL_PX * BeaconCodec.CELLS || base + lastX * 4 + 4 > data.capacity()) return NONE

        val swap = data.order() == ByteOrder.LITTLE_ENDIAN
        var mask = 0
        for (i in 0 until BeaconCodec.CELLS) {
            val read = data.getInt(base + (BeaconCodec.CELL_PX * i + BeaconCodec.CELL_PX / 2) * 4)
            val px = if (swap) Integer.reverseBytes(read) else read
            if ((px ushr 24) + (px ushr 16 and 255) + (px ushr 8 and 255) > WHITE_SUM) mask = mask or (1 shl i)
        }

        return mask
    }

    /** Strip v2 frame of a buffer, or null when it holds none. Allocates; tests only. */
    fun sampleStrip(data: ByteBuffer, stride: Int, width: Int, height: Int): BeaconV2.Frame? {
        val cells = IntArray(BeaconV2.CELLS)
        if (readStrip(data, stride, width, height, cells) == NONE) return null

        return BeaconV2.decode(cells) ?: BeaconV2.decode(cells, swapped = true)
    }

    /**
     * Reads the v2 cells (same row and cell size as v1) into [into]: each channel is on above half, so 16-bit and dithered
     * surfaces read the same. Returns 1 when a cell changed, 0 when none did, [NONE] when the buffer is too small.
     */
    internal fun readStrip(data: ByteBuffer, stride: Int, width: Int, height: Int, into: IntArray = stripCells): Int {
        val pitch = if (stride > 0) stride else width
        val base = (height - ROW_FROM_BOTTOM) * pitch * 4
        val px = BeaconCodec.CELL_PX
        val lastX = px * (BeaconV2.FIRST_CELL + BeaconV2.CELLS - 1) + px / 2
        if (base < 0 || width <= lastX || base + lastX * 4 + 4 > data.capacity()) return NONE

        val swap = data.order() == ByteOrder.LITTLE_ENDIAN
        var changed = 0
        for (i in 0 until BeaconV2.CELLS) {
            val read = data.getInt(base + (px * (BeaconV2.FIRST_CELL + i) + px / 2) * 4)
            val p = if (swap) Integer.reverseBytes(read) else read
            val cell = (if (p ushr 24 > CHANNEL_ON) 4 else 0) or (if (p ushr 16 and 255 > CHANNEL_ON) 2 else 0) or (if (p ushr 8 and 255 > CHANNEL_ON) 1 else 0)
            if (into[i] != cell) changed = 1
            into[i] = cell
        }

        return changed
    }

    /**
     * After [readStrip]: true when a new whole message differs from the last one handed over; it is then [pendingUi].
     * The checksum stands in for v1's two-sample debounce, so a torn frame is dropped, never delivered.
     */
    @Synchronized
    internal fun stripStep(changed: Boolean, now: Long): Boolean {
        // Decode only when a cell changed; the byte order of the buffer (RGBA or BGRA) is whichever one the magic fits.
        if (changed) stripFrame = BeaconV2.decode(stripCells) ?: BeaconV2.decode(stripCells, swapped = true)
        val frame = stripFrame ?: return false

        countMenuTap(frame, lost = now - uiAt >= STALE_MS)
        uiAt = now
        if (!changed) return false
        val ui = assembler.add(frame)?.let(BeaconUi::of) ?: return false
        if (ui == uiEmitted) return false

        uiEmitted = ui
        pendingUi = ui

        return true
    }

    /**
     * The addon's count of Quick Options taps. Only one more than the count before is a tap: the first count after a start or a lost
     * beacon is where counting begins, a UI load starts again at 0, and an addon without the count sends 0.
     */
    private fun countMenuTap(frame: BeaconV2.Frame, lost: Boolean) {
        if (frame.index != 0) return
        val taps = frame.payload[BeaconV2.MENU_TAPS].toInt() and 255
        if (!lost && menuTaps != NONE && taps == menuTaps % 255 + 1) menuDue = true
        menuTaps = taps
    }

    /** True once for each tap on Quick Options. */
    @Synchronized
    internal fun takeMenuTap() = menuDue.also { menuDue = false }

    /** True when the last valid v2 frame is older than [STALE_MS] and null must be delivered. */
    @Synchronized
    internal fun expireUi(now: Long): Boolean {
        if (uiEmitted == null || now - uiAt < STALE_MS) return false

        uiEmitted = null
        pendingUi = null
        assembler.reset()

        return true
    }

    internal fun decode(raw: Int): Int? = if (raw == NONE) null else BeaconCodec.decode(BooleanArray(BeaconCodec.CELLS) { raw shr it and 1 == 1 })

    /** Debounce: true when a new payload has been held for [SAME_SAMPLES] valid frames and is now [pending]. Invalid frames are skipped. */
    @Synchronized
    internal fun step(raw: Int, now: Long): Boolean {
        // Decode only when the cells change, so a steady beacon costs no allocation.
        if (raw != seenRaw) {
            seenRaw = raw
            seenBits = decode(raw) ?: NONE
        }
        val bits = seenBits
        if (bits == NONE) return false

        sampleAt = now
        if (bits != candidate) {
            candidate = bits
            same = 1
        } else if (same < SAME_SAMPLES) same++
        if (same < SAME_SAMPLES || bits == emitted) return false

        emitted = bits
        pending = bits

        return true
    }

    /** True when the last valid frame is older than [STALE_MS] and null must be delivered. */
    @Synchronized
    internal fun expire(now: Long): Boolean {
        if (emitted == NONE || now - sampleAt < STALE_MS) return false

        emitted = NONE
        candidate = NONE
        same = 0
        pending = NONE

        return true
    }

    @Synchronized
    internal fun reset() {
        seenRaw = NONE
        seenBits = NONE
        candidate = NONE
        same = 0
        emitted = NONE
        pending = NONE
        sampleAt = 0L
        stripCells.fill(NONE)
        stripFrame = null
        assembler.reset()
        uiAt = 0L
        uiEmitted = null
        pendingUi = null
        menuTaps = NONE
        menuDue = false
        logged = false
        warned = false
    }
}
