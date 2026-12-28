/* Loads another program's file into memory without starting it, then calls go(), whose
 * address triggers the emulator to translate that whole program. No C runtime. */
#include <windows.h>

static void done(const char* msg, DWORD len, UINT code) {
    DWORD n;
    HANDLE f = CreateFileA("C:\\hello.txt", GENERIC_WRITE, 0, 0, CREATE_ALWAYS, 0, 0);
    if (f != INVALID_HANDLE_VALUE) { WriteFile(f, msg, len, &n, 0); CloseHandle(f); }
    ExitProcess(code);
}
#define DONE(s, c) done(s, sizeof(s) - 1, c)

__attribute__((dllexport, noinline)) void go(void) { DONE("translated\n", 0); }

void start(void) {
    HMODULE m = LoadLibraryExA("C:\\game.exe", 0, DONT_RESOLVE_DLL_REFERENCES);
    if (!m) DONE("game file did not load\n", 1);
    if (m != (HMODULE)0x140000000) DONE("game file is not at its own address\n", 2);
    go();
}
