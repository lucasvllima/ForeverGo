/*
 * wow-screen-size.exe <width> <height> [seconds]
 *
 * Gives the running game another screen size, for a phone that is folded or unfolded while playing. It runs on the game's own
 * Wine desktop and uses normal Windows calls only: it asks Wine for the new display mode and sizes the game's window to it.
 * The game itself is not touched. Exit code 0: both were accepted.
 *
 * With [seconds] it starts before the game and waits that long for its window. The client reads the monitor when it makes the
 * window and looks at the window again about two seconds later: a change in between is taken along with the start.
 */
#include <windows.h>
#include <stdio.h>
#include <stdlib.h>

#define GAME_WINDOW "waApplication Window"
#define DESKTOPS "Software\\Wine\\Explorer\\Desktops"
#define TRIES 5
#define SETTLE_MS 600

static LONG ask(DWORD width, DWORD height) {
    DEVMODEA mode = {.dmSize = sizeof mode, .dmFields = DM_PELSWIDTH | DM_PELSHEIGHT, .dmPelsWidth = width, .dmPelsHeight = height};
    return ChangeDisplaySettingsExA(NULL, &mode, NULL, 0, NULL);
}

/* The game's window, once it fills the desktop (or has been there for five seconds): by then the client has read the monitor. */
static int wait_for_game(int seconds) {
    int there = 0;
    for (int left = seconds * 20; left > 0; left--, Sleep(50)) {
        RECT r;
        HWND game = FindWindowA(GAME_WINDOW, NULL);
        if (!game) continue;
        if (++there > 100) return 1;
        if (IsWindowVisible(game) && GetWindowRect(game, &r) && r.right - r.left >= GetSystemMetrics(SM_CXSCREEN) &&
            r.bottom - r.top >= GetSystemMetrics(SM_CYSCREEN)) {
            Sleep(SETTLE_MS);
            return 1;
        }
    }
    return 0;
}

int main(int argc, char **argv) {
    int width = argc > 2 ? atoi(argv[1]) : 0, height = argc > 2 ? atoi(argv[2]) : 0;
    if (width < 320 || height < 240 || width > 16384 || height > 16384) return 2;
    if (argc > 3 && !wait_for_game(atoi(argv[3]))) return 7;

    /* Wine offers this size as a mode of its virtual desktop besides the standard ones. */
    char size[32];
    int length = snprintf(size, sizeof size, "%dx%d", width, height) + 1;
    if (RegSetKeyValueA(HKEY_CURRENT_USER, DESKTOPS, "Default", REG_SZ, size, length)) return 3;

    LONG result = DISP_CHANGE_BADMODE;
    for (int i = 0; i < TRIES && result != DISP_CHANGE_SUCCESSFUL; i++) {
        if (i) Sleep(150);
        /* Asking for the size it already has makes Wine read the list of modes again. */
        DEVMODEA now = {.dmSize = sizeof now};
        if (EnumDisplaySettingsA(NULL, ENUM_CURRENT_SETTINGS, &now)) ask(now.dmPelsWidth, now.dmPelsHeight);
        result = ask(width, height);
    }
    if (result != DISP_CHANGE_SUCCESSFUL) return 4;

    Sleep(300);
    HWND game = FindWindowA(GAME_WINDOW, NULL);
    if (!game) return 5;
    return SetWindowPos(game, NULL, 0, 0, width, height, SWP_NOZORDER | SWP_NOACTIVATE | SWP_ASYNCWINDOWPOS) ? 0 : 6;
}
