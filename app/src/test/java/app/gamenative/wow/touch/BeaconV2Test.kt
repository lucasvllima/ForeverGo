package app.gamenative.wow.touch

import java.io.File
import java.nio.ByteBuffer
import java.nio.ByteOrder
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test

class BeaconV2Test {
    private class Case(val seq: Int, val payload: ByteArray, val chunks: List<IntArray>)

    /** The fixture beacon_spec.lua checks the Lua encoder against (written by an independent Python encoder). */
    private val cases by lazy {
        val file = listOf("src/test/lua/beacon_v2_fixture.txt", "app/src/test/lua/beacon_v2_fixture.txt").map(::File).first { it.exists() }
        file.readLines().filter { it.isNotBlank() && !it.startsWith("#") }.map { line ->
            val f = line.split(" ")
            val payload = if (f[1] == "-") ByteArray(0) else f[1].chunked(2).map { it.toInt(16).toByte() }.toByteArray()
            Case(f[0].toInt(), payload, f.drop(2).map { cells -> cells.map { it - '0' }.toIntArray() })
        }
    }

    private fun padded(payload: ByteArray, chunks: Int) = payload.copyOf(chunks * BeaconV2.CHUNK)

    @Before fun clear() = BeaconReader.reset()

    @Test fun fixtureRoundTrip() {
        assertEquals(5, cases.size)
        for (case in cases) {
            val assembler = BeaconV2.Assembler()
            var message: ByteArray? = null
            case.chunks.forEachIndexed { index, cells ->
                val frame = BeaconV2.decode(cells)
                assertNotNull("seq ${case.seq} chunk $index", frame)
                assertEquals(case.seq, frame!!.seq)
                assertEquals(index, frame.index)
                assertEquals(case.chunks.size, frame.count)
                message = assembler.add(frame)
                assertEquals("complete only on the last chunk", index == case.chunks.lastIndex, message != null)
            }
            assertArrayEquals(padded(case.payload, case.chunks.size), message)
        }
    }

    @Test fun corruptedCellIsRejected() {
        for (case in cases) for (cells in case.chunks) for (i in cells.indices) {
            val bad = cells.copyOf().also { it[i] = (it[i] + 1) % 8 }
            assertNull("seq ${case.seq} cell $i", BeaconV2.decode(bad) ?: BeaconV2.decode(bad, swapped = true))
        }
        assertNull(BeaconV2.decode(IntArray(10)))
    }

    @Test fun assemblerTakesChunksInAnyOrderAndEmitsOnce() {
        val case = cases.first { it.chunks.size == 3 }
        val frames = case.chunks.map { BeaconV2.decode(it)!! }
        val assembler = BeaconV2.Assembler()
        assertNull(assembler.add(frames[2]))
        assertNull(assembler.add(frames[0]))
        assertNull(assembler.add(frames[2]))
        assertArrayEquals(padded(case.payload, 3), assembler.add(frames[1]))
        assertNull("a repeated chunk of a delivered message", assembler.add(frames[0]))
        val other = BeaconV2.decode(cases.first { it.seq == 42 }.chunks[0])!!
        assertNotNull("a new seq starts over", assembler.add(other))
    }

    @Test fun uiPayload() {
        val movie = BeaconUi.of(cases.first { it.seq == 1 }.payload.copyOf(9))
        assertTrue(movie.movie)
        assertNull(movie.edit)
        // seq 42: flags 3, left 0x1234, top 0xabcd, right 0xffff, bottom 0x0001.
        val both = BeaconUi.of(cases.first { it.seq == 42 }.payload)
        assertTrue(both.movie)
        val box = both.edit!!
        assertEquals(0x1234 / 65535f, box.left, 1e-6f)
        assertEquals(0xabcd / 65535f, box.top, 1e-6f)
        assertEquals(1f, box.right, 1e-6f)
        assertEquals(1 / 65535f, box.bottom, 1e-6f)
        assertEquals(BeaconUi(false, null), BeaconUi.of(ByteArray(12)))
    }

    /** v1 cells 0-29 (black/white) then the v2 cells, 4 x 4 px each along the bottom-left edge over a mid-grey screen. */
    private fun frame(
        v1: Int,
        v2: IntArray,
        width: Int = 400,
        height: Int = 40,
        bgra: Boolean = false,
        order: ByteOrder = ByteOrder.BIG_ENDIAN,
        on: Int = 255,
        off: Int = 0,
    ): ByteBuffer {
        val v1cells = BooleanArray(BeaconCodec.CELLS)
        booleanArrayOf(true, false, true, true).copyInto(v1cells)
        for (i in 0 until BeaconCodec.PAYLOAD) v1cells[4 + i] = v1 shr i and 1 == 1
        v1cells[BeaconCodec.CELLS - 2] = Integer.bitCount(v1) % 2 == 1
        v1cells[BeaconCodec.CELLS - 1] = true

        val buf = ByteBuffer.allocateDirect(width * height * 4).order(order)
        for (y in 0 until height) for (x in 0 until width) {
            val cell = x / BeaconCodec.CELL_PX
            val bottom = y >= height - BeaconCodec.CELL_PX
            val v = when {
                !bottom || cell >= BeaconCodec.CELLS + BeaconV2.CELLS -> -1
                cell < BeaconCodec.CELLS -> if (v1cells[cell]) 7 else 0
                else -> v2[cell - BeaconCodec.CELLS]
            }
            // Pixels alternate a little around the target, as a dithered or 16-bit surface would leave them.
            val jitter = if ((x + y) % 2 == 0) -6 else 6
            fun ch(bit: Int) = if (v < 0) 128 else ((if (v and bit != 0) on else off) + jitter).coerceIn(0, 255)
            val (r, g, b) = Triple(ch(4), ch(2), ch(1))
            val at = (y * width + x) * 4
            buf.put(at, (if (bgra) b else r).toByte())
            buf.put(at + 1, g.toByte())
            buf.put(at + 2, (if (bgra) r else b).toByte())
            buf.put(at + 3, 255.toByte())
        }

        return buf
    }

    @Test fun readerReadsBothStripsInEveryByteOrder() {
        val case = cases.first { it.seq == 42 }
        for (bgra in listOf(false, true)) for (order in listOf(ByteOrder.BIG_ENDIAN, ByteOrder.LITTLE_ENDIAN)) {
            val buf = frame(0b101, case.chunks[0], bgra = bgra, order = order, on = 248, off = 8)
            assertEquals("v1 unchanged next to v2", 0b101, BeaconReader.sample(buf, 400, 400, 40))
            val got = BeaconReader.sampleStrip(buf, 400, 400, 40)
            assertNotNull("bgra=$bgra order=$order", got)
            assertArrayEquals(case.payload.copyOf(BeaconV2.CHUNK), got!!.payload)
        }
    }

    @Test fun readerNeedsTheWholeStrip() {
        val cells = cases[0].chunks[0]
        assertNull(BeaconReader.sampleStrip(frame(0, cells, width = 300), 300, 300, 40))
        assertNull("an old addon: v1 only", BeaconReader.sampleStrip(frame(1, IntArray(BeaconV2.CELLS)), 400, 400, 40))
    }

    @Test fun stripStepDeliversEachMessageOnceThenGoesStale() {
        val (idle, movie) = cases.first { it.seq == 0 } to cases.first { it.seq == 1 }
        fun feed(cells: IntArray, now: Long): Boolean {
            val read = BeaconReader.readStrip(frame(0, cells), 400, 400, 40)
            return read >= 0 && BeaconReader.stripStep(read == 1, now)
        }

        assertTrue(feed(idle.chunks[0], 0))
        assertFalse("same frame again", feed(idle.chunks[0], 16))
        assertTrue(feed(movie.chunks[0], 32))
        val torn = movie.chunks[0].copyOf().also { it[20] = 7 - it[20] }
        assertFalse("a torn frame is dropped", feed(torn, 48))
        assertFalse("the last valid frame was at 32", BeaconReader.expireUi(32 + 1499))
        assertTrue(BeaconReader.expireUi(32 + 1500))
        assertFalse("expires once", BeaconReader.expireUi(32 + 1600))
        assertTrue("the same message is delivered again after it went stale", feed(movie.chunks[0], 2000))
    }

    /** What Beacon.lua paints with [taps] on Quick Options; [flags] is another part of the message. */
    private fun strip(taps: Int, seq: Int = taps, flags: Int = 0): IntArray {
        val bytes = IntArray(18)
        bytes[0] = 0x47
        bytes[1] = 2
        bytes[2] = seq
        bytes[3] = 1
        bytes[4] = flags
        bytes[4 + 9] = taps
        var (a, b) = 0 to 0
        for (n in 0 until 16) {
            a = (a + bytes[n]) % 255
            b = (b + a) % 255
        }
        bytes[16] = b
        bytes[17] = a
        val bits = bytes.flatMap { byte -> (7 downTo 0).map { byte shr it and 1 } }

        return IntArray(BeaconV2.CELLS) { bits[3 * it] * 4 + bits[3 * it + 1] * 2 + bits[3 * it + 2] }
    }

    /** One presented frame, as onFrame reads it: true when it opens the Quick Menu. */
    private fun opens(cells: IntArray, now: Long): Boolean {
        val read = BeaconReader.readStrip(frame(0, cells), 400, 400, 40)
        BeaconReader.stripStep(read == 1, now)

        return BeaconReader.takeMenuTap()
    }

    @Test fun oneTapOpensOnceAndTheNextTapOpensAgain() {
        assertFalse(opens(strip(0), 0))
        assertTrue(opens(strip(1), 16))
        for (n in 2..20) assertFalse("the same frame again", opens(strip(1), n * 16L))
        assertFalse("another part of the message changed", opens(strip(1, seq = 2, flags = 1), 400))
        assertTrue(opens(strip(2, seq = 3, flags = 1), 500))
        assertFalse(opens(strip(2, seq = 3, flags = 1), 516))
    }

    @Test fun aTornFrameNeitherOpensNorLosesATap() {
        assertFalse(opens(strip(4), 0))
        val torn = strip(5).also { it[20] = 7 - it[20] }
        assertFalse(opens(torn, 16))
        assertTrue(opens(strip(5), 32))
        assertFalse(opens(torn, 48))
        assertFalse(opens(strip(5), 64))
    }

    @Test fun theFirstReadAfterAStartOpensNothing() {
        assertFalse(opens(strip(1), 0))
        BeaconReader.reset()
        assertFalse(opens(strip(2), 16))
        assertTrue(opens(strip(3), 32))
    }

    @Test fun aLostBeaconStartsCountingAnew() {
        assertFalse(opens(strip(1), 0))
        assertFalse("back with a count one higher", opens(strip(2), 1500))
        assertFalse("back unchanged", opens(strip(2), 4000))
        assertTrue("the next tap opens", opens(strip(3), 4016))
        assertTrue(BeaconReader.expireUi(4016 + 1500))
        assertFalse(opens(strip(4), 6000))
        assertTrue(opens(strip(5), 6016))
    }

    @Test fun aUiLoadOpensNothing() {
        assertFalse(opens(strip(7), 0))
        assertFalse(opens(strip(0), 16))
        assertTrue(opens(strip(1), 32))
        assertFalse(opens(strip(0), 48))
    }

    @Test fun onlyOneMoreIsATap() {
        assertFalse(opens(strip(3), 0))
        assertFalse(opens(strip(9), 16))
        assertFalse(opens(strip(3), 32))
        assertFalse(opens(strip(255), 48))
        assertTrue("255 goes round to 1", opens(strip(1), 64))
    }

    @Test fun anOldAddonOpensNothing() {
        assertFalse(opens(IntArray(BeaconV2.CELLS), 0))
        cases.filter { it.chunks.size == 1 }.forEachIndexed { n, case -> assertFalse(opens(case.chunks[0], 16L * (n + 1))) }
        for (n in 0..9) assertFalse(opens(strip(0, seq = n, flags = n % 2), 200 + 16L * n))
    }

    @Test fun anOldAppReadsTheSameMessage() {
        fun ui(cells: IntArray) = BeaconUi.of(BeaconV2.decode(cells)!!.payload)
        assertEquals(ui(strip(0, flags = 1)), ui(strip(200, flags = 1)))
    }
}
