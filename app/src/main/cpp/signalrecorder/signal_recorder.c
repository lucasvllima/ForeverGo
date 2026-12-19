/*
 * Signal test build: records who sends the signals that stop Wine and the app. It changes no outcome: every signal still
 * reaches the handler, or the default action, it had before.
 *
 * Used twice. Preloaded into every Wine process, where FOREVERGO_SIGNAL_LOG names the log, it wraps sigaction() and signal()
 * so the record survives Wine installing its own handlers, and notes the stop signals the process sends and its exit code.
 * Loaded by the app (SignalLog.kt), it only watches the app's own stop signals.
 *
 * The handler uses raw system calls only. Besides async-signal safety: Wine keeps the TEB in x18, which Android's libc
 * uses as its shadow call stack, and the preloaded libredirect replaces open() and read().
 *
 * SIGQUIT isn't watched: ART dumps threads with it, and wineserver ends Wine threads with it.
 */

#define _GNU_SOURCE

#include <dlfcn.h>
#include <errno.h>
#include <fcntl.h>
#include <jni.h>
#include <signal.h>
#include <stdint.h>
#include <stdlib.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <time.h>
#include <unistd.h>

#define EXPORT __attribute__((visibility("default")))
#define PROC_MAX 700
#define CMDLINE_MAX 240
#define HIGH_FD 500

static int log_fd = -1;
static int in_app;
static pid_t started_pid;

static long raw(long n, long a, long b, long c, long d, long e, long f)
{
    register long x8 __asm__("x8") = n;
    register long x0 __asm__("x0") = a;
    register long x1 __asm__("x1") = b;
    register long x2 __asm__("x2") = c;
    register long x3 __asm__("x3") = d;
    register long x4 __asm__("x4") = e;
    register long x5 __asm__("x5") = f;
    __asm__ volatile("svc #0" : "+r"(x0) : "r"(x8), "r"(x1), "r"(x2), "r"(x3), "r"(x4), "r"(x5) : "memory", "cc");
    return x0;
}

static long with_errno(long result)
{
    if (result >= 0 || result < -4095) return result;
    errno = (int)-result;
    return -1;
}

/* ---- one log line, without libc ---- */

struct line { int n; char text[1400]; };

static void put_char(struct line *l, char c) { if (l->n < (int)sizeof(l->text) - 1) l->text[l->n++] = c; }

static void put(struct line *l, const char *s) { while (*s) put_char(l, *s++); }

static void put_number(struct line *l, uint64_t value, unsigned base)
{
    char digits[24];
    int n = 0;
    do { digits[n++] = "0123456789abcdef"[value % base]; value /= base; } while (value);
    while (n) put_char(l, digits[--n]);
}

static void put_int(struct line *l, long value)
{
    if (value < 0) put_char(l, '-');
    put_number(l, value < 0 ? -(uint64_t)value : (uint64_t)value, 10);
}

static void begin(struct line *l, const char *what)
{
    struct timespec now = {0, 0};
    raw(SYS_clock_gettime, CLOCK_REALTIME, (long)&now, 0, 0, 0, 0);
    l->n = 0;
    put_int(l, now.tv_sec * 1000 + now.tv_nsec / 1000000);
    put_char(l, ' ');
    put(l, what);
}

static void end(struct line *l)
{
    l->text[l->n++] = '\n';
    raw(SYS_write, log_fd, (long)l->text, l->n, 0, 0, 0);
}

static void put_signal(struct line *l, int sig)
{
    const char *name = sig == SIGINT ? "SIGINT" : sig == SIGTERM ? "SIGTERM" : sig == SIGHUP ? "SIGHUP" : sig == SIGKILL ? "SIGKILL" : "signal";
    put(l, name);
    put_char(l, '(');
    put_int(l, sig);
    put_char(l, ')');
}

static long read_proc(long pid, const char *file, char *out, long size)
{
    struct line path;
    long fd, n;

    path.n = 0;
    put(&path, "/proc/");
    put_int(&path, pid);
    put(&path, file);
    path.text[path.n] = 0;
    fd = raw(SYS_openat, AT_FDCWD, (long)path.text, O_RDONLY | O_CLOEXEC, 0, 0, 0);
    if (fd < 0) return -1;
    n = raw(SYS_read, fd, (long)out, size - 1, 0, 0, 0);
    raw(SYS_close, fd, 0, 0, 0, 0, 0);
    if (n < 0) return -1;
    out[n] = 0;
    return n;
}

/* pid=1 ppid=1 pgrp=1 name=(wine) cmd=[...]; a process that has exited but wasn't reaped yet still has its name. */
static void put_process(struct line *l, long pid)
{
    char text[PROC_MAX];
    char *open, *close = 0, *p;
    long n, i, slash, limit;
    int field;

    put(l, "pid=");
    put_int(l, pid);
    if (pid <= 0) return;
    n = read_proc(pid, "/stat", text, sizeof(text));
    if (n <= 0)
    {
        put(l, raw(SYS_kill, pid, 0, 0, 0, 0, 0) == -ESRCH ? " (already gone)" : " (still there, but Android hides it)");
        return;
    }
    for (open = text; *open && *open != '('; open++) {}
    for (p = open; *p; p++) if (*p == ')') close = p;
    if (!close) return;
    /* ") S ppid pgrp session ..." */
    p = close + 1;
    if (*p) p++;
    if (*p == 'Z') put(l, " (exited)");
    if (*p) p++;
    for (field = 0; field < 2; field++)
    {
        put(l, field ? " pgrp=" : " ppid=");
        while (*p == ' ') p++;
        while (*p && *p != ' ') put_char(l, *p++);
    }
    close[1] = 0;
    put(l, " name=");
    put(l, open);
    n = read_proc(pid, "/cmdline", text, sizeof(text));
    if (n <= 0) return;
    while (n > 0 && !text[n - 1]) n--;
    put(l, " cmd=[");
    limit = l->n + CMDLINE_MAX;
    /* Arguments end in a NUL; the folders of a Unix path only make the line longer. "/exec" stays. */
    for (i = 0; i < n && l->n < limit; i++)
    {
        if (text[i] == '/' && (!i || !text[i - 1]))
            for (slash = i + 1; slash < n && text[slash]; slash++) if (text[slash] == '/') i = slash + 1;
        if (i < n) put_char(l, (unsigned char)text[i] < ' ' ? ' ' : text[i]);
    }
    put_char(l, ']');
}

/* Every process of this uid, for the app: after its own end nobody is left to look. */
static void log_processes(void)
{
    struct entry { uint64_t ino; int64_t off; unsigned short len; unsigned char type; char name[]; };
    _Alignas(8) char buffer[1024];
    struct line l;
    struct stat info;
    long fd = raw(SYS_openat, AT_FDCWD, (long)"/proc", O_RDONLY | O_DIRECTORY | O_CLOEXEC, 0, 0, 0);
    long uid = raw(SYS_getuid, 0, 0, 0, 0, 0, 0);
    long n, at, pid;
    const char *c;

    if (fd < 0) return;
    while ((n = raw(SYS_getdents64, fd, (long)buffer, sizeof(buffer), 0, 0, 0)) > 0)
    {
        for (at = 0; at < n; at += ((struct entry *)(buffer + at))->len)
        {
            const char *name = ((struct entry *)(buffer + at))->name;
            for (pid = 0, c = name; *c >= '0' && *c <= '9'; c++) pid = pid * 10 + (*c - '0');
            if (*c || c == name) continue;
            if (raw(SYS_newfstatat, fd, (long)name, (long)&info, 0, 0, 0) || info.st_uid != uid) continue;
            begin(&l, "running ");
            put_process(&l, pid);
            end(&l);
        }
    }
    raw(SYS_close, fd, 0, 0, 0, 0, 0);
}

/* ---- receiving ---- */

static const int watched[] = { SIGINT, SIGTERM, SIGHUP };
#define WATCHED (int)(sizeof(watched) / sizeof(watched[0]))

/* What each signal did before this library, or what the program asked for since. */
static struct sigaction wanted[WATCHED];

static int (*next_sigaction)(int, const struct sigaction *, struct sigaction *);
static sighandler_t (*next_signal)(int, sighandler_t);
static int (*next_raise)(int);
static int (*next_pthread_kill)(pthread_t, int);

static void *next(const char *name)
{
    void *symbol = dlsym(RTLD_NEXT, name);
    return symbol ? symbol : dlsym(dlopen("libc.so", RTLD_NOW), name);
}

static void resolve(void)
{
    if (next_sigaction) return;
    next_signal = (sighandler_t(*)(int, sighandler_t))next("signal");
    next_raise = (int (*)(int))next("raise");
    next_pthread_kill = (int (*)(pthread_t, int))next("pthread_kill");
    next_sigaction = (int (*)(int, const struct sigaction *, struct sigaction *))next("sigaction");
}

static int watched_index(int sig)
{
    int i;
    for (i = 0; i < WATCHED; i++) if (watched[i] == sig) return i;
    return -1;
}

static void put_sender(struct line *l, const siginfo_t *info)
{
    int code = info->si_code;

    put(l, " si_code=");
    put_int(l, code);
    if (code > 0) { put(l, code == SI_KERNEL ? " (SI_KERNEL)" : ""); put(l, " sent by the kernel itself, there is no sending process"); return; }
    if (code != SI_USER && code != SI_QUEUE && code != SI_TKILL) { put(l, " without a sending process"); return; }
    put(l, code == SI_USER ? " (SI_USER, kill)" : code == SI_QUEUE ? " (SI_QUEUE, sigqueue)" : " (SI_TKILL, tgkill or raise)");
    put(l, " si_pid=");
    put_int(l, info->si_pid);
    put(l, " si_uid=");
    put_int(l, info->si_uid);
    if (!info->si_pid) { put(l, " sender: pid 0, so the kernel or a process outside this one's view, not an unknown app process"); return; }
    put(l, " sender: ");
    put_process(l, info->si_pid);
}

static void recorder(int sig, siginfo_t *info, void *context)
{
    const struct sigaction *action = &wanted[watched_index(sig)];
    /* The kernel's own layout of struct sigaction: all zero is the default action. */
    unsigned long reset[4] = { 0, 0, 0, 0 };
    struct line l;

    begin(&l, in_app ? "SIGNAL app got " : "SIGNAL got ");
    put_signal(&l, sig);
    put_sender(&l, info);
    put(&l, " receiver: ");
    put_process(&l, raw(SYS_getpid, 0, 0, 0, 0, 0, 0));
    end(&l);
    if (in_app) log_processes();

    if (action->sa_handler == SIG_IGN) return;
    if (action->sa_handler != SIG_DFL) { action->sa_sigaction(sig, info, context); return; }
    /* Blocked while this handler runs, so it takes effect as soon as it returns. */
    raw(SYS_rt_sigaction, sig, (long)reset, 0, 8, 0, 0);
    raw(SYS_tgkill, raw(SYS_getpid, 0, 0, 0, 0, 0, 0), raw(SYS_gettid, 0, 0, 0, 0, 0, 0), sig, 0, 0, 0);
}

static int install(int sig, const struct sigaction *action, struct sigaction *old)
{
    struct sigaction mine = *action;

    if (action->sa_handler != SIG_IGN)
    {
        mine.sa_sigaction = recorder;
        mine.sa_flags |= SA_SIGINFO | (action->sa_handler == SIG_DFL ? SA_ONSTACK | SA_RESTART : 0);
    }
    return next_sigaction(sig, &mine, old);
}

static void watch(void)
{
    struct sigaction current;
    int i;

    for (i = 0; i < WATCHED; i++)
    {
        if (next_sigaction(watched[i], NULL, &current) || current.sa_sigaction == recorder) continue;
        wanted[i] = current;
        install(watched[i], &current, NULL);
    }
}

EXPORT int sigaction(int sig, const struct sigaction *action, struct sigaction *old)
{
    struct sigaction before, installed;
    int i = watched_index(sig), result;

    resolve();
    if (i < 0 || log_fd < 0) return next_sigaction(sig, action, old);

    before = wanted[i];
    if (action) wanted[i] = *action;
    result = action ? install(sig, action, &installed) : next_sigaction(sig, NULL, &installed);
    if (result) { wanted[i] = before; return result; }
    if (old) *old = installed.sa_sigaction == recorder ? before : installed;
    return 0;
}

EXPORT int sigaction64(int sig, const struct sigaction64 *action, struct sigaction64 *old)
{
    /* The same struct on 64-bit Android. */
    return sigaction(sig, (const struct sigaction *)action, (struct sigaction *)old);
}

EXPORT sighandler_t signal(int sig, sighandler_t handler)
{
    struct sigaction action = { 0 }, old;

    resolve();
    if (watched_index(sig) < 0 || log_fd < 0) return next_signal(sig, handler);
    action.sa_handler = handler;
    action.sa_flags = SA_RESTART;
    return sigaction(sig, &action, &old) ? SIG_ERR : old.sa_handler;
}

/* ---- sending ---- */

static void log_send(const char *how, long target, int sig, void *caller)
{
    int saved_errno = errno;
    struct line l;
    Dl_info where;

    if (log_fd < 0 || (watched_index(sig) < 0 && sig != SIGKILL)) return;
    begin(&l, "SEND ");
    put(&l, how);
    put_char(&l, ' ');
    put_signal(&l, sig);
    put(&l, " to ");
    if (target == 0) put(&l, "pid=0 (the sender's whole process group)");
    else if (target == -1) put(&l, "pid=-1 (every process it may signal)");
    else if (target < 0) { put(&l, "the whole process group "); put_int(&l, -target); }
    else put_process(&l, target);
    put(&l, " called from ");
    if (dladdr(caller, &where) && where.dli_fname)
    {
        const char *name = where.dli_fname, *c;
        for (c = name; *c; c++) if (*c == '/') name = c + 1;
        put(&l, name);
        put(&l, "+0x");
        put_number(&l, (uintptr_t)caller - (uintptr_t)where.dli_fbase, 16);
    }
    put(&l, " sender: ");
    put_process(&l, getpid());
    end(&l);
    errno = saved_errno;
}

#define CALLER __builtin_return_address(0)

EXPORT int kill(pid_t pid, int sig)
{
    log_send("kill", pid, sig, CALLER);
    return (int)with_errno(raw(SYS_kill, pid, sig, 0, 0, 0, 0));
}

EXPORT int killpg(pid_t group, int sig)
{
    log_send("killpg", -(long)group, sig, CALLER);
    if (group < 0) { errno = EINVAL; return -1; }
    return (int)with_errno(raw(SYS_kill, -group, sig, 0, 0, 0, 0));
}

EXPORT int tgkill(int group, int thread, int sig)
{
    log_send("tgkill", group, sig, CALLER);
    return (int)with_errno(raw(SYS_tgkill, group, thread, sig, 0, 0, 0));
}

EXPORT int raise(int sig)
{
    resolve();
    log_send("raise", getpid(), sig, CALLER);
    return next_raise(sig);
}

EXPORT int pthread_kill(pthread_t thread, int sig)
{
    resolve();
    log_send("pthread_kill", getpid(), sig, CALLER);
    return next_pthread_kill(thread, sig);
}

/* ---- leaving ---- */

/* Wine passes its whole 32-bit status here; the parent only ever sees the lowest byte. */
static void log_exit(int status)
{
    struct line l;

    /* Wine forks a short-lived helper for every program it starts. */
    if (log_fd < 0 || (!status && getpid() != started_pid)) return;
    begin(&l, "EXIT status=");
    put_int(&l, status);
    put(&l, " (0x");
    put_number(&l, (unsigned)status, 16);
    put(&l, ") ");
    put_process(&l, getpid());
    end(&l);
}

/* Also where exit() and a return from main() end up. */
EXPORT void _exit(int status)
{
    log_exit(status);
    for (;;) raw(SYS_exit_group, status, 0, 0, 0, 0, 0);
}

/* wineserver and ntdll signal threads through syscall(). On arm64 a variadic call passes these the same way. */
EXPORT long recorded_syscall(long n, long a, long b, long c, long d, long e, long f) __asm__("syscall");
long recorded_syscall(long n, long a, long b, long c, long d, long e, long f)
{
    if (n == SYS_kill || n == SYS_tkill || n == SYS_rt_sigqueueinfo) log_send("syscall", a, (int)b, CALLER);
    else if (n == SYS_tgkill || n == SYS_rt_tgsigqueueinfo) log_send("syscall tgkill", a, (int)c, CALLER);
    else if (n == SYS_exit_group) log_exit((int)a);
    return with_errno(raw(n, a, b, c, d, e, f));
}

/* ---- starting ---- */

/* Kept away from the low numbers, which programs close or reuse. */
static int open_log(const char *path)
{
    int fd = (int)raw(SYS_openat, AT_FDCWD, (long)path, O_WRONLY | O_APPEND | O_CREAT | O_CLOEXEC, 0600, 0, 0);
    int high;

    if (fd < 0) return -1;
    high = (int)raw(SYS_fcntl, fd, F_DUPFD_CLOEXEC, HIGH_FD, 0, 0, 0);
    if (high < 0) return fd;
    raw(SYS_close, fd, 0, 0, 0, 0, 0);
    return high;
}

__attribute__((constructor)) static void start_in_wine(void)
{
    const char *path = getenv("FOREVERGO_SIGNAL_LOG");
    struct line l;

    if (!path) return;
    resolve();
    log_fd = open_log(path);
    if (log_fd < 0) return;
    started_pid = getpid();
    begin(&l, "START ");
    put_process(&l, getpid());
    end(&l);
    watch();
}

/* For each launch: the same descriptor moves on to the new launch's file, so the handler never sees a closed one. */
EXPORT jboolean Java_app_gamenative_wow_debug_SignalLog_nativeWatch(JNIEnv *env, jobject self, jstring path)
{
    const char *name = (*env)->GetStringUTFChars(env, path, NULL);
    int fd = name ? open_log(name) : -1;

    (void)self;
    if (name) (*env)->ReleaseStringUTFChars(env, path, name);
    if (fd < 0) return JNI_FALSE;
    if (log_fd >= 0)
    {
        raw(SYS_dup3, fd, log_fd, O_CLOEXEC, 0, 0, 0);
        raw(SYS_close, fd, 0, 0, 0, 0, 0);
        return JNI_TRUE;
    }
    in_app = 1;
    resolve();
    log_fd = fd;
    watch();
    return JNI_TRUE;
}
