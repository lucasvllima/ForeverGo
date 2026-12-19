package app.gamenative.wow.debug

import android.content.Context
import android.os.Process
import androidx.test.core.app.ApplicationProvider
import java.io.File
import java.util.zip.ZipFile
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

@RunWith(RobolectricTestRunner::class)
class SignalLogTest {
    private val context: Context = ApplicationProvider.getApplicationContext()

    private fun launch(at: Long, text: String) =
        File(SignalLog.dir(context).apply { mkdirs() }, "launch-$at.log").apply { writeText(text) }

    @Test
    fun theReportHoldsTheSignalWithoutTheLogin() {
        launch(1797708202583, "1797708202589 SIGNAL got SIGINT(2) si_code=0 (SI_USER, kill) si_pid=77 si_uid=2000 sender: pid=77 cmd=[x s3cretPass]\n")

        val zip = DebugReport.build(context, emptyList(), null, listOf("s3cretPass"))
        val text = ZipFile(zip).use { z -> z.getInputStream(z.getEntry("signals.log")).readBytes().decodeToString() }

        assertTrue(text, "Stop signals received: 1" in text)
        assertTrue(text, "pid 77, uid 2000 (adb shell): never seen running" in text)
        assertTrue(text, Regex("""\d\d-\d\d \d\d:\d\d:\d\d\.589 SIGNAL got""").containsMatchIn(text))
        assertFalse(text, "s3cretPass" in text)
    }

    @Test
    fun namesASenderThatWasGoneByThen() {
        launch(
            1797708202583,
            "1797708202580 START pid=5 ppid=1 pgrp=5 name=(wineserver) cmd=[wineserver -k]\n" +
                "1797708202589 SIGNAL got SIGINT(2) si_code=0 si_pid=5 si_uid=${Process.myUid()} sender: pid=5 (already gone)\n",
        )
        val report = SignalLog.report(context)
        assertTrue(report, "pid 5, uid ${Process.myUid()} (this app): pid=5 ppid=1 pgrp=5 name=(wineserver)" in report)
    }

    @Test
    fun keepsEightLaunchesAndWorksWithDebugLoggingOff() {
        (1L..12L).forEach { launch(1797708200000 + it, "") }
        val file = SignalLog.start(context)!!
        val names = SignalLog.dir(context).list()!!.sorted()
        assertEquals(8, names.size)
        assertEquals(file.name, names.last())
        assertTrue("debug logging off" in file.readText())
    }

    @Test
    fun readsAProcessWithSpacesAndBracketsInItsName() {
        val proc = File(context.cacheDir, "4711").apply { mkdirs() }
        File(proc, "stat").writeText("4711 (a b) c) S 12 34 34 0 -1")
        File(proc, "cmdline").writeText("/data/bin/wine\u0000explorer\u0000")
        assertEquals("pid=4711 ppid=12 pgrp=34 name=(a b) c) cmd=[wine explorer]", SignalLog.describe(proc))
    }

    @Test
    fun explainsTheStatus() {
        assertTrue("0xC000013A" in SignalLog.exitText(58))
        assertTrue("ended by signal 2" in SignalLog.exitText(130))
        assertEquals("exit code 0", SignalLog.exitText(0))
    }
}
