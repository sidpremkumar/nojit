// Stand-ins for the parts of Madeira not built into this test app yet.
#include <pthread.h>
#include <setjmp.h>
#include <stdio.h>
#include <stdlib.h>

_Thread_local jmp_buf wine_ios_exit_jmpbuf;  // one per Windows "process" thread
_Thread_local pthread_t wine_ios_main_thread;
_Thread_local volatile int wine_ios_exit_code, wine_ios_exit_initialized;
const char wine_build[] = "wine-test";

long NtGdiGetDCDword(void) { static int said; if (!said++) fprintf(stderr, "[stub] NtGdiGetDCDword\n"); return 0; }
long __wine_get_opengl_driver(void) { static int said; if (!said++) fprintf(stderr, "[stub] __wine_get_opengl_driver\n"); return 0; }
long __wine_get_vulkan_driver(void) { static int said; if (!said++) fprintf(stderr, "[stub] __wine_get_vulkan_driver\n"); return 0; }
const void *dwrite_unix_call_funcs[512];
const void *dwrite_unix_call_wow64_funcs[512];
const void *dxmt_d3d9_unix_call_wow64_funcs[512];
const void *dxmt_winemetal_unix_call_funcs[512];
const void *dxmt_winemetal_unix_call_wow64_funcs[512];
long fatal_error(void) { static int said; if (!said++) fprintf(stderr, "[stub] fatal_error\n"); return 0; }
volatile int g_madeira_srv_direct;
volatile int g_madeira_srv_eco_follow;
volatile int g_madeira_srv_fgetpath;
volatile int g_madeira_srv_idle_us;
volatile int g_madeira_srv_log_all;
volatile int g_wineserver_should_stop;
long ios_client_procs_release(void) { static int said; if (!said++) fprintf(stderr, "[stub] ios_client_procs_release\n"); return 0; }
long ios_win32u_window_teardown(void) { static int said; if (!said++) fprintf(stderr, "[stub] ios_win32u_window_teardown\n"); return 0; }
long madeira_gl_count_call(void) { static int said; if (!said++) fprintf(stderr, "[stub] madeira_gl_count_call\n"); return 0; }
long madeira_gl_wow64_calls(void) { static int said; if (!said++) fprintf(stderr, "[stub] madeira_gl_wow64_calls\n"); return 0; }
long madeira_swap_late_wrap_metal(void) { static int said; if (!said++) fprintf(stderr, "[stub] madeira_swap_late_wrap_metal\n"); return 0; }
long madeira_wmt_released_class(void) { static int said; if (!said++) fprintf(stderr, "[stub] madeira_wmt_released_class\n"); return 0; }
const void *secur32_unix_call_funcs[512];
const void *secur32_unix_call_wow64_funcs[512];
long win32u_unix_lib_init(void) { static int said; if (!said++) fprintf(stderr, "[stub] win32u_unix_lib_init\n"); return 0; }
long wine_launched_process_did_exit(void) { static int said; if (!said++) fprintf(stderr, "[stub] wine_launched_process_did_exit\n"); return 0; }
long wine_open_link_requested(void) { static int said; if (!said++) fprintf(stderr, "[stub] wine_open_link_requested\n"); return 0; }
long wine_steam_run_requested(void) { static int said; if (!said++) fprintf(stderr, "[stub] wine_steam_run_requested\n"); return 0; }
const void *winegstreamer_unix_call_funcs[512];
const void *winegstreamer_unix_call_wow64_funcs[512];
long winios_direct_cursor_reader(void) { static int said; if (!said++) fprintf(stderr, "[stub] winios_direct_cursor_reader\n"); return 0; }
long winios_hidpad_get_state(void) { static int said; if (!said++) fprintf(stderr, "[stub] winios_hidpad_get_state\n"); return 0; }
long winios_hidpad_set_output(void) { static int said; if (!said++) fprintf(stderr, "[stub] winios_hidpad_set_output\n"); return 0; }
long winios_pDestroyWindow(void) { static int said; if (!said++) fprintf(stderr, "[stub] winios_pDestroyWindow\n"); return 0; }
long winios_phase(void) { static int said; if (!said++) fprintf(stderr, "[stub] winios_phase\n"); return 0; }
