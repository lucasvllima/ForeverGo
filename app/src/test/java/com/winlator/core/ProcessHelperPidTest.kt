package com.winlator.core

import java.io.ByteArrayInputStream
import java.io.ByteArrayOutputStream
import java.io.InputStream
import java.io.OutputStream
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class ProcessHelperPidTest {
    private open class FakeProcess(
        private val repr: String,
        private val pidValue: Long? = null,
    ) : Process() {
        override fun getOutputStream(): OutputStream = ByteArrayOutputStream()
        override fun getInputStream(): InputStream = ByteArrayInputStream(ByteArray(0))
        override fun getErrorStream(): InputStream = ByteArrayInputStream(ByteArray(0))
        override fun waitFor(): Int = 0
        override fun exitValue(): Int = 0
        override fun destroy() = Unit
        override fun toString(): String = repr
        @Suppress("unused")
        fun pid(): Long = pidValue ?: throw UnsupportedOperationException()
    }

    private class FieldOnlyProcess(@Suppress("unused") private val pid: Int) : FakeProcess("CustomProcess")

    @Test
    fun parsesOpenJdkProcessImplToString() {
        assertEquals(25174, ProcessHelper.parsePidFromToString("Process[pid=25174, exitValue=\"not exited\"]"))
        assertEquals(42, ProcessHelper.parsePidFromToString("Process[pid=42, exitValue=0]"))
    }

    @Test
    fun parsesLegacyUnixProcessToString() {
        assertEquals(18114, ProcessHelper.parsePidFromToString("UNIXProcess[pid=18114]"))
        assertEquals(99, ProcessHelper.parsePidFromToString("Process[pid=99]"))
    }

    @Test
    fun ignoresInvalidOrMissingPidInToString() {
        assertEquals(-1, ProcessHelper.parsePidFromToString(null))
        assertEquals(-1, ProcessHelper.parsePidFromToString("Process[exitValue=0]"))
        assertEquals(-1, ProcessHelper.parsePidFromToString("Process[pid=0]"))
        assertEquals(-1, ProcessHelper.parsePidFromToString("Process[mypid=123]"))
        assertEquals(-1, ProcessHelper.parsePidFromToString("Process[pid=99999999999999]"))
    }

    @Test
    fun extractsPidFromPublicProcessPidMethod() {
        val process = FakeProcess("OpaqueProcess", pidValue = 31337L)
        assertEquals(31337, ProcessHelper.extractPid(process))
    }

    @Test
    fun fallsBackToToStringWhenPublicPidMethodThrows() {
        val process = FakeProcess("Process[pid=24680, exitValue=\"not exited\"]", pidValue = null)
        assertEquals(24680, ProcessHelper.extractPid(process))
    }

    @Test
    fun fallsBackToReflectiveFieldWhenNeitherPublicMethodNorToStringWorks() {
        val process = FieldOnlyProcess(13579)
        assertEquals(13579, ProcessHelper.extractPid(process))
    }

    @Test
    fun returnsMinusOneInsteadOfThrowingWhenNothingExposesPid() {
        val process = FakeProcess("OpaqueProcess", pidValue = null)
        assertEquals(-1, ProcessHelper.extractPid(process))
    }

    @Test
    fun extractsRealOsPidFromLiveProcess() {
        val process = Runtime.getRuntime().exec(arrayOf("/bin/sh", "-c", "exit 0"))
        try {
            val pid = ProcessHelper.extractPid(process)
            assertTrue("Expected positive PID, got $pid", pid > 0)
        } finally {
            process.waitFor()
        }
    }
}
