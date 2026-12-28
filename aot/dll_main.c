#include <stdio.h>
#include "dll_load.h"
static void out(const char* s) { puts(s); fflush(stdout); }
int main(void) { return dll_load() ? 2 : dll_test(out) != 0; }
