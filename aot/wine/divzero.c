/* Divides by zero and checks that Windows reports it the way a PC would. No C runtime. */
#include <windows.h>

static void done(const char* msg, DWORD len, UINT code) {
    DWORD n;
    HANDLE f = CreateFileA("C:\\hello.txt", GENERIC_WRITE, 0, 0, CREATE_ALWAYS, 0, 0);
    if (f != INVALID_HANDLE_VALUE) { WriteFile(f, msg, len, &n, 0); CloseHandle(f); }
    ExitProcess(code);
}
#define DONE(s, c) done(s, sizeof(s) - 1, c)

static LONG CALLBACK caught(EXCEPTION_POINTERS* e) {
    if (e->ExceptionRecord->ExceptionCode == EXCEPTION_INT_DIVIDE_BY_ZERO) DONE("divide by zero caught\n", 0);
    DONE("some other exception\n", 2);
    return EXCEPTION_CONTINUE_SEARCH;
}

void start(void) {
    volatile unsigned zero = 0, one = 1;
    AddVectoredExceptionHandler(1, caught);
    one = one / zero;
    DONE("no exception raised\n", 1);
}
