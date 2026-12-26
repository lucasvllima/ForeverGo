package com.winlator.core;

import android.os.Process;
import android.util.Log;

import app.gamenative.BuildConfig;

import java.io.BufferedReader;
import java.io.File;
import java.io.FileInputStream;
import java.io.FileNotFoundException;
import java.io.IOException;
import java.io.InputStream;
import java.io.InputStreamReader;
import java.nio.charset.StandardCharsets;
import java.lang.reflect.Field;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.TimeUnit;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

public abstract class ProcessHelper {
    public static final boolean PRINT_DEBUG = false;
    private static final ArrayList<Callback<String>> debugCallbacks = new ArrayList<>();
    private static final byte SIGCONT = 18;
    private static final byte SIGSTOP = 19;
    private static final byte SIGTERM = 15;
    private static final byte SIGKILL = 9;
    private static final long LEFTOVER_WAIT_MS = 1000;
    private static final long RUNNING_WAIT_MS = 5000;
    static final int LIVE = 1;
    static final int LEFTOVER = 2;
    private static final int COMM_MAX = 15;
    private static final Pattern PID_IN_TO_STRING = Pattern.compile("\\bpid=(\\d+)\\b");

    /** Set true when a pause sweep is in progress; cleared by resumeAllWineProcesses() so the
     *  background verification thread does not re-stop processes that were already resumed. */
    private static volatile boolean pauseActive = false;
    private static final Object pauseSignalLock = new Object();

    public static void suspendProcess(int pid) {
        Process.sendSignal(pid, SIGSTOP);
    }

    public static void resumeProcess(int pid) {
        Process.sendSignal(pid, SIGCONT);
    }

    public static void terminateProcess(int pid) {
        Process.sendSignal(pid, SIGTERM);
//        Log.d("ProcessHelper", "Process terminated with pid: " + pid);
    }

    public static void killProcess(int pid) {
        Process.sendSignal(pid, SIGKILL);
    }

    public static void terminateAllWineProcesses() {
        List<String> processes = listWineProcesses();
        app.gamenative.wow.debug.SignalLog.logCaller("sends SIGTERM to " + processes);
        for (String process : processes) {
            terminateProcess(Integer.parseInt(process));
        }
    }

    public static void killAllWineProcesses() {
        killAllWineProcesses(new File("/proc"), Process.myUid(), Process.myPid());
    }

    private static void killAllWineProcesses(File proc, int myUid, int myPid) {
        List<String> processes = listWineProcesses(proc, myUid, myPid, LIVE | LEFTOVER);
        app.gamenative.wow.debug.SignalLog.logCaller("sends SIGKILL to " + processes);
        for (String process : processes) {
            killProcess(Integer.parseInt(process));
        }
    }

    public static void hardKillStaleWineProcesses() throws InterruptedException {
        hardKillStaleWineProcesses(new File("/proc"), Process.myUid(), Process.myPid());
    }

    static void hardKillStaleWineProcesses(File proc, int myUid, int myPid) throws InterruptedException {
        long start = System.nanoTime();
        List<String> remaining = listWineProcesses(proc, myUid, myPid, LIVE);
        List<String> leftovers = listWineProcesses(proc, myUid, myPid, LEFTOVER);

        if (remaining.isEmpty() && leftovers.isEmpty()) return;

        Log.w("ProcessHelper", String.format(
            "Found stale Wine processes before launch; hard-killing: %s, without a main thread: %s", remaining, leftovers));

        killAllWineProcesses(proc, myUid, myPid);

        long waitedMs;
        do {
            Thread.sleep(100);
            remaining = listWineProcesses(proc, myUid, myPid, LIVE);
            leftovers = listWineProcesses(proc, myUid, myPid, LEFTOVER);
            waitedMs = (System.nanoTime() - start) / 1_000_000;
        } while ((!remaining.isEmpty() && waitedMs < RUNNING_WAIT_MS) || (!leftovers.isEmpty() && waitedMs < LEFTOVER_WAIT_MS));

        // Nothing more can be done about these, so they must not keep the player from the game.
        if (!leftovers.isEmpty()) Log.w("ProcessHelper", "Launching beside Wine processes that survived SIGKILL: " + leftovers);

        if (!remaining.isEmpty()) {
            Log.w("ProcessHelper", String.format(
                "Wine processes still present after hard-kill: %s",
                String.join(", ", remaining)));
            throw new IllegalStateException(
                "Wine processes still present after hard-kill attempt: " + String.join(", ", remaining));
        }
    }

    public static void pauseAllWineProcesses() {
        pauseActive = true;

        // Send SIGSTOP immediately on the calling thread so processes stop as fast as possible.
        for (String pid : listWineProcesses()) {
            suspendProcess(Integer.parseInt(pid));
        }

        // Verify + retry on a background thread — never block the caller (may be the main thread).
        //noinspection resource — shutdown() is called after execute(); try-with-resources not available on Android Java 8
        ExecutorService verifier = Executors.newSingleThreadExecutor();
        verifier.execute(() -> {
            // Give the kernel 50 ms to deliver SIGSTOP before reading /proc status.
            try { Thread.sleep(50); } catch (InterruptedException ignored) {}

            // A fresh scan: retries a signal that was silently dropped (e.g. SELinux deny) and stops one that started after the first.
            for (String pid : listWineProcesses()) {
                synchronized (pauseSignalLock) {
                    if (!pauseActive) return;
                    int parsedPid = Integer.parseInt(pid);
                    if (!isProcessStopped(parsedPid)) {
                        suspendProcess(parsedPid);
                    }
                }
            }
        });
        verifier.shutdown(); // no new tasks; existing task runs to completion
    }

    private static boolean isProcessStopped(int pid) {
        try (BufferedReader br = new BufferedReader(
                new InputStreamReader(new FileInputStream("/proc/" + pid + "/status")))) {
            String line;
            while ((line = br.readLine()) != null) {
                if (line.startsWith("State:")) {
                    // Extract the single state character after "State:" and optional whitespace.
                    // 'T' = stopped (SIGSTOP), 't' = tracing stop — both mean suspended.
                    String trimmed = line.substring("State:".length()).trim();
                    char state = trimmed.isEmpty() ? 0 : trimmed.charAt(0);
                    return state == 'T' || state == 't';
                }
            }
        } catch (FileNotFoundException ignored) {
            // Process already gone — counts as stopped.
        } catch (IOException ignored) {
            // Unreadable status (unlikely for same-UID process) — assume not stopped so retry fires.
            return false;
        }
        return true;
    }

    public static void resumeAllWineProcesses() {
        // Clear the flag and send SIGCONT atomically with the pause-signal lock so the
        // background verifier thread cannot re-stop a process after we send SIGCONT.
        synchronized (pauseSignalLock) {
            pauseActive = false;
            for (String process : listWineProcesses()) {
                resumeProcess(Integer.parseInt(process));
            }
        }
    }

    public static int exec(String command) {
        return exec(command, null);
    }

    public static int exec(String command, String[] envp) {
        return exec(command, envp, null);
    }

    public static int exec(String command, String[] envp, File workingDir) {
        return exec(command, envp, workingDir, null);
    }

    // Execute the command and capture its output.
    // Use ProcessBuilder to merge stderr into stdout
    // Deadlock-safe strategy:
    //   includeStderr=true  - redirectErrorStream(true): stderr merged into stdout at the OS
    //                         level, single pipe, zero deadlock risk.
    //   includeStderr=false - streams are kept separate; a daemon thread drains and discards
    //                         stderr concurrently so the 64 KB pipe buffer never fills while
    //                         the main thread reads stdout. This keeps stdout clean for callers
    //                         such as SteamTokenLogin
    public static String execWithOutput(String command, String[] envp, File workingDir, boolean includeStderr) {
        return execWithOutput(command, envp, workingDir, includeStderr, -1);
    }

    public static String execWithOutput(String command, String[] envp, File workingDir, boolean includeStderr, int timeoutSeconds) {
        StringBuilder output = new StringBuilder();
        final StringBuilder stdoutBuf = new StringBuilder();
        final StringBuilder stderrBuf = new StringBuilder();
        Thread stdoutDrainer = null;
        Thread stderrDrainer = null;
        try {
            if (BuildConfig.MODERN_ANDROID) command = "/system/bin/linker64 " + command;

            if (BuildConfig.DEBUG) {
                Log.d("ProcessHelper", "Executing with output: " + Arrays.toString(splitCommand(command)) + ", " + Arrays.toString(envp) + ", " + workingDir);
            }

            ProcessBuilder pb = new ProcessBuilder(splitCommand(command));
            Map<String, String> env = pb.environment();
            env.clear();
            if (envp != null) {
                for (String kv : envp) {
                    int eq = kv.indexOf('=');
                    if (eq > 0) env.put(kv.substring(0, eq), kv.substring(eq + 1));
                }
            }
            if (workingDir != null) pb.directory(workingDir);

            java.lang.Process process = pb.start();

            final InputStream stdoutStream = process.getInputStream();
            stdoutDrainer = new Thread(() -> {
                try (BufferedReader r = new BufferedReader(new InputStreamReader(stdoutStream))) {
                    String l;
                    while ((l = r.readLine()) != null) stdoutBuf.append(l).append("\n");
                } catch (IOException ignored) {}
            }, "stdout-drainer");
            stdoutDrainer.setDaemon(true);
            stdoutDrainer.start();

            final InputStream stderrStream = process.getErrorStream();
            stderrDrainer = new Thread(() -> {
                try (BufferedReader r = new BufferedReader(new InputStreamReader(stderrStream))) {
                    String l;
                    while ((l = r.readLine()) != null) {
                        if (includeStderr) stderrBuf.append(l).append("\n");
                    }
                } catch (IOException ignored) {}
            }, "stderr-drainer");
            stderrDrainer.setDaemon(true);
            stderrDrainer.start();

            boolean timedOut = false;
            if (timeoutSeconds > 0) {
                boolean finished = process.waitFor(timeoutSeconds, TimeUnit.SECONDS);
                if (!finished) {
                    timedOut = true;
                    process.destroyForcibly();
                    try {
                        process.waitFor(timeoutSeconds, TimeUnit.SECONDS);
                    } catch (InterruptedException e) {
                        Thread.currentThread().interrupt();
                    }
                    output.append("Error: Process timeout after ").append(timeoutSeconds).append(" seconds");
                }
            } else {
                process.waitFor();
            }

            try { stdoutStream.close(); } catch (IOException ignored) {}
            try { stderrStream.close(); } catch (IOException ignored) {}

            // After a timeout, a child the command started can still hold the pipes open; don't wait on them.
            long drainWaitMs = timedOut ? 200 : 5_000;
            stdoutDrainer.join(drainWaitMs);
            if (stdoutDrainer.isAlive()) {
                stdoutDrainer.interrupt();
            }

            stderrDrainer.join(drainWaitMs);
            if (stderrDrainer.isAlive()) {
                stderrDrainer.interrupt();
            }

            output.append(stdoutBuf);
            if (includeStderr) output.append(stderrBuf);
        } catch (Exception e) {
            output.append("Error: ").append(e.getMessage());
        }

        return output.toString().trim();
    }

    public static int exec(String command, String[] envp, File workingDir, Callback<Integer> terminationCallback) {
        int pid = -1;
        java.lang.Process process = null;
        try {
            if (BuildConfig.MODERN_ANDROID) command = "/system/bin/linker64 " + command;

            if (BuildConfig.DEBUG) {
                Log.d("ProcessHelper", "Executing: " + Arrays.toString(splitCommand(command)) + ", " + Arrays.toString(envp) + ", " + workingDir);
            }

            process = Runtime.getRuntime().exec(splitCommand(command), envp, workingDir);

            pid = extractPid(process);
            if (pid <= 0) {
                Log.w("ProcessHelper", "Could not determine PID for started process: " + process);
            }

            if (!debugCallbacks.isEmpty()) {
                createDebugThread(process.getInputStream());
                createDebugThread(process.getErrorStream());
            }
//            Uncomment the following lines to see logs from wine
//            createDebugThread(process.getInputStream(), "STDOUT", pid);
//            createDebugThread(process.getErrorStream(), "STDERR", pid);

            if (terminationCallback != null) createWaitForThread(process, terminationCallback);
        }
        catch (Exception e) {
            Log.e("ProcessHelper", "Failed to execute command: " + e);
            if (process != null) process.destroyForcibly();
            if (terminationCallback != null) terminationCallback.call(-1);
        }
        return pid;
    }

    /**
     * Extracts the OS PID of a started {@link java.lang.Process} without failing on Android 17+,
     * where ART switched to OpenJDK's {@code java.lang.ProcessImpl} and blocked hidden-API
     * reflection on its {@code pid} field.
     */
    static int extractPid(java.lang.Process process) {
        if (process == null) return -1;

        // 1. Public java.lang.Process.pid() (Java 9+ / Android 17+), looked up on the public
        //    base class so this compiles against Android SDK <= 36 without touching private classes.
        try {
            Object result = java.lang.Process.class.getMethod("pid").invoke(process);
            if (result instanceof Number) {
                int pid = ((Number) result).intValue();
                if (pid > 0) return pid;
            }
        } catch (Throwable ignored) {}

        // 2. Parse `Process[pid=12345, ...]` / `UNIXProcess[pid=12345]` from toString() — no reflection.
        int parsed = parsePidFromToString(process.toString());
        if (parsed > 0) return parsed;

        // 3. Legacy fallback for older Android runtimes if toString() doesn't include `pid=<n>`.
        try {
            Field pidField = process.getClass().getDeclaredField("pid");
            pidField.setAccessible(true);
            int pid = pidField.getInt(process);
            pidField.setAccessible(false);
            if (pid > 0) return pid;
        } catch (Throwable ignored) {}

        return -1;
    }

    static int parsePidFromToString(String text) {
        if (text == null) return -1;
        Matcher matcher = PID_IN_TO_STRING.matcher(text);
        if (!matcher.find()) return -1;
        try {
            int pid = Integer.parseInt(matcher.group(1));
            return pid > 0 ? pid : -1;
        } catch (NumberFormatException ignored) {
            return -1;
        }
    }

    public static java.lang.Process startProcess(String command, String[] envp, File workingDir) {
        try {
            if (BuildConfig.MODERN_ANDROID) command = "/system/bin/linker64 " + command;

            if (BuildConfig.DEBUG) {
                Log.d("ProcessHelper", "Executing: " + Arrays.toString(splitCommand(command)) + ", " + Arrays.toString(envp) + ", " + workingDir);
            }

            java.lang.Process process = Runtime.getRuntime().exec(splitCommand(command), envp, workingDir);
            if (!debugCallbacks.isEmpty()) {
                createDebugThread(process.getInputStream());
                createDebugThread(process.getErrorStream());
            }

            return process;
        } catch (Exception e) {
            Log.e("ProcessHelper", "Failed to execute command: " + e);
            return null;
        }
    }

    private static final java.util.concurrent.atomic.AtomicInteger ioThreadId = new java.util.concurrent.atomic.AtomicInteger(1);
    private static final java.util.concurrent.ExecutorService processIoExecutor = Executors.newCachedThreadPool(r -> {
        Thread t = new Thread(r, "process-io-" + ioThreadId.getAndIncrement());
        t.setDaemon(true);
        return t;
    });

    private static void createDebugThread(final InputStream inputStream) {
        processIoExecutor.execute(() -> {
            try (BufferedReader reader = new BufferedReader(new InputStreamReader(inputStream))) {
                String line;
                while ((line = reader.readLine()) != null) {
                    if (PRINT_DEBUG) System.out.println(line);
                    synchronized (debugCallbacks) {
                        if (!debugCallbacks.isEmpty()) {
                            for (Callback<String> callback : debugCallbacks) callback.call(line);
                        }
                    }
                }
            }
            catch (java.io.InterruptedIOException e) {
                // Expected when process.destroy() is called - silently ignore
            }
            catch (IOException e) {
                Log.e("ProcessHelper", "Error on debug thread: " + e);
            }
        });
    }

    private static void createDebugThread(final InputStream inputStream, final String streamType, final int pid) {
        processIoExecutor.execute(() -> {
            try (BufferedReader reader = new BufferedReader(new InputStreamReader(inputStream))) {
                String line;
                while ((line = reader.readLine()) != null) {
                    // Always log to debug log
                    if (streamType != null && pid != -1) {
                        Log.d("ProcessOutput", "[PID:" + pid + "][" + streamType + "] " + line);
                    } else {
                        // Always log even if streamType/pid not provided
                        Log.d("ProcessOutput", line);
                    }

                    if (PRINT_DEBUG) System.out.println(line);
                    synchronized (debugCallbacks) {
                        if (!debugCallbacks.isEmpty()) {
                            for (Callback<String> callback : debugCallbacks) callback.call(line);
                        }
                    }
                }
            }
            catch (IOException e) {}
        });
    }


    private static void createWaitForThread(java.lang.Process process, final Callback<Integer> terminationCallback) {
        processIoExecutor.execute(new Runnable() {
            @Override
            public void run() {
                try {
                    int status = process.waitFor();
                    terminationCallback.call(status);
                }
                catch (InterruptedException e) {
                    Log.e("ProcessHelper", "Error waiting for process termination", e);
                }
            }
        });
    }

    public static void removeAllDebugCallbacks() {
        synchronized (debugCallbacks) {
            debugCallbacks.clear();
        }
    }

    public static void addDebugCallback(Callback<String> callback) {
        synchronized (debugCallbacks) {
            if (!debugCallbacks.contains(callback)) debugCallbacks.add(callback);
        }
    }

    public static void removeDebugCallback(Callback<String> callback) {
        synchronized (debugCallbacks) {
            debugCallbacks.remove(callback);
        }
    }

    public static String[] splitCommand(String command) {
        ArrayList<String> result = new ArrayList<>();
        boolean startedQuotes = false;
        String value = "";
        char currChar, nextChar;
        for (int i = 0, count = command.length(); i < count; i++) {
            currChar = command.charAt(i);
            char quoteChar = '"';

            if (startedQuotes) {
                if (currChar == quoteChar) {
                    startedQuotes = false;
                    if (!value.isEmpty()) {
                        value += quoteChar;
                        result.add(value);
                        value = "";
                    }
                }
                else value += currChar;
            }
            else if (currChar == '"' || currChar == '\'') {
                if (currChar == '\'') quoteChar = '\'';
                startedQuotes = true;
                value += quoteChar;
            }
            else {
                nextChar = i < count-1 ? command.charAt(i+1) : '\0';
                if (currChar == ' ' || (currChar == '\\' && nextChar == ' ')) {
                    if (currChar == '\\') {
                        value += ' ';
                        i++;
                    }
                    else if (!value.isEmpty()) {
                        result.add(value);
                        value = "";
                    }
                }
                else {
                    value += currChar;
                    if (i == count-1) {
                        result.add(value);
                        value = "";
                    }
                }
            }
        }

        return result.toArray(new String[0]);
    }

    public static String getAffinityMaskAsHexString(String cpuList) {
        String[] values = cpuList.split(",");
        int affinityMask = 0;
        for (String value : values) {
            byte index = Byte.parseByte(value);
            affinityMask |= (int)Math.pow(2, index);
        }
        return Integer.toHexString(affinityMask);
    }

    public static int getAffinityMask(String cpuList) {
        if (cpuList == null || cpuList.isEmpty()) return 0;
        String[] values = cpuList.split(",");
        int affinityMask = 0;
        for (String value : values) {
            byte index = Byte.parseByte(value);
            affinityMask |= (int)Math.pow(2, index);
        }
        return affinityMask;
    }

    public static int getAffinityMask(boolean[] cpuList) {
        int affinityMask = 0;
        for (int i = 0; i < cpuList.length; i++) {
            if (cpuList[i]) affinityMask |= (int)Math.pow(2, i);
        }
        return affinityMask;
    }

    public static int getAffinityMask(int from, int to) {
        int affinityMask = 0;
        for (int i = from; i < to; i++) affinityMask |= (int)Math.pow(2, i);
        return affinityMask;
    }

    /** Wine processes with a command line, for checks that must not wait on a leftover {@link #LEFTOVER}. */
    public static List<String> listRunningWineProcesses() {
        return listWineProcesses(new File("/proc"), Process.myUid(), Process.myPid(), LIVE);
    }

    /** Every Wine process of this app: what the start, stop, pause and resume signal. */
    public static List<String> listWineProcesses() {
        return listWineProcesses(new File("/proc"), Process.myUid(), Process.myPid(), LIVE | LEFTOVER);
    }

    static List<String> listWineProcesses(File proc, int myUid, int myPid, int kinds) {
        List<String> pids = new ArrayList<>();
        for (String pid : listPids(proc)) if ((wineProcessKind(proc, pid, myUid, myPid) & kinds) != 0) pids.add(pid);
        return pids;
    }

    /**
     * {@link #LIVE}, {@link #LEFTOVER} or 0. Only a process of this app's UID other than the app itself, running a Windows program or
     * Wine's own: Wine sets a program's command line to its Windows path, and a process that is still starting has the wine binary in it.
     * Once the main thread has exited, the kernel gives an empty command line while the other threads can go on using a whole core; such
     * a leftover is known by its kernel name.
     */
    static int wineProcessKind(File proc, String pid, int myUid, int myPid) {
        if (Integer.parseInt(pid) == myPid) return 0;

        try (
            FileInputStream cmdline = new FileInputStream(new File(proc, pid + "/cmdline"));
            BufferedReader status = new BufferedReader(new InputStreamReader(new FileInputStream(new File(proc, pid + "/status"))));
        ) {
            String name = "", state = "", uid = "", threads = "", line;
            while ((line = status.readLine()) != null) {
                String value = line.substring(line.indexOf(':') + 1).trim();
                if (line.startsWith("Name:")) name = value;
                else if (line.startsWith("State:")) state = value;
                else if (line.startsWith("Uid:")) uid = value.split("\\s+")[0];
                else if (line.startsWith("Threads:")) threads = value;
            }
            if (!uid.equals(String.valueOf(myUid))) return 0;

            String command = new String(readAll(cmdline), StandardCharsets.UTF_8);
            if (!command.isEmpty()) return isWineCommandLine(command) ? LIVE : 0;

            // The count includes the exited main thread. Alone it is a true zombie, which uses nothing and can't be killed.
            boolean zombie = (state.startsWith("Z") || state.startsWith("X")) && (threads.equals("1") || threads.equals("0"));
            return !zombie && isWineProcessName(name) ? LEFTOVER : 0;
        }
        catch (IOException ignored) {
            // The process exited while we were looking at it.
            return 0;
        }
    }

    /** Whether an argument names a Windows program or a Wine binary (wine, wine64, wineserver, wine-preloader). */
    static boolean isWineCommandLine(String cmdline) {
        for (String arg : cmdline.split("[\\x00 ]")) {
            String base = arg.substring(Math.max(arg.lastIndexOf('/'), arg.lastIndexOf('\\')) + 1).toLowerCase(Locale.ROOT);
            if (base.startsWith("wine") || base.endsWith(".exe")) return true;
        }
        return false;
    }

    private static byte[] readAll(InputStream in) throws IOException {
        java.io.ByteArrayOutputStream out = new java.io.ByteArrayOutputStream();
        byte[] buffer = new byte[4096];
        for (int n; (n = in.read(buffer)) != -1; ) out.write(buffer, 0, n);
        return out.toByteArray();
    }

    /**
     * Whether a kernel process name, cut to 15 characters, is a Windows program. Not "linker64": PulseAudio and our helper
     * programs have that name too, and a Wine process only has it until its program is loaded.
     */
    static boolean isWineProcessName(String name) {
        if (name.contains("wine") || name.endsWith(".exe") || name.equals("wow-session-bri")) return true;
        return name.length() == COMM_MAX && (name.endsWith(".ex") || name.endsWith(".e") || name.endsWith("."));
    }

    private static String[] listPids(File proc) {
        String[] pids = proc.list((dir, name) -> name.matches("[0-9]+") && new File(dir, name).isDirectory());
        return pids != null ? pids : new String[0];
    }
}
