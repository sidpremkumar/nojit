/* The smallest Windows program: writes one file and exits. No C runtime. */
#include <windows.h>
void start(void) {
    static const char msg[] = "hello from Windows\n";
    DWORD n;
    HANDLE f = CreateFileA("C:\\hello.txt", GENERIC_WRITE, 0, 0, CREATE_ALWAYS, 0, 0);
    if (f != INVALID_HANDLE_VALUE) { WriteFile(f, msg, sizeof(msg) - 1, &n, 0); CloseHandle(f); }
    ExitProcess(f == INVALID_HANDLE_VALUE ? 1 : 0);
}
