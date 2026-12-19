/* Stands in for a Wine process: run.sh preloads the recorder into it. */
#define _GNU_SOURCE
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/syscall.h>
#include <unistd.h>

static volatile sig_atomic_t got_pid, got_code, got_context, got_sig;

static void wine_handler(int sig, siginfo_t *info, void *context)
{
    got_pid = info->si_pid;
    got_code = info->si_code;
    got_context = ((ucontext_t *)context)->uc_mcontext.pc != 0;
    got_sig = sig;
}

static void check(int ok, const char *what)
{
    if (ok) return;
    printf("FAILED %s\n", what);
    fflush(stdout);
    abort();
}

int main(int argc, char **argv)
{
    const char *mode = argc > 1 ? argv[1] : "";
    struct sigaction action = { 0 }, old;

    if (!strcmp(mode, "send")) return kill(atoi(argv[2]), atoi(argv[3])) ? 1 : 0;
    if (!strcmp(mode, "syscall")) return syscall(SYS_tgkill, atoi(argv[2]), atoi(argv[2]), SIGINT) ? 1 : 0;

    if (!strcmp(mode, "handler"))
    {
        check(!sigaction(SIGINT, NULL, &old) && old.sa_handler == SIG_DFL, "the program must not see the recorder");
        action.sa_sigaction = wine_handler;
        action.sa_flags = SA_SIGINFO | SA_RESTART | SA_ONSTACK;
        check(!sigaction(SIGINT, &action, &old) && old.sa_handler == SIG_DFL, "the first old action");
        check(!sigaction(SIGINT, &action, &old) && old.sa_sigaction == wine_handler, "the second old action");
        check(signal(SIGTERM, SIG_IGN) == SIG_DFL, "signal() returns the old action");
        check(signal(SIGTERM, SIG_IGN) == SIG_IGN, "signal() keeps ignoring");
    }
    if (!strcmp(mode, "ignore")) signal(SIGINT, SIG_IGN);

    printf("ready\n");
    fflush(stdout);
    while (!got_sig) pause();
    printf("handler sig=%d pid=%d code=%d context=%d\n", got_sig, got_pid, got_code, got_context);
    fflush(stdout);
    _exit((int)0xC000013A);
}
