// Stand-ins for the parts of Madeira the graphics test app leaves out.
#include <pthread.h>
#include <setjmp.h>
#include <stdio.h>
#include <stdlib.h>
_Thread_local jmp_buf wine_ios_exit_jmpbuf;  // one per Windows "process" thread
_Thread_local pthread_t wine_ios_main_thread;
_Thread_local volatile int wine_ios_exit_code, wine_ios_exit_initialized;
const char wine_build[] = "wine-test";
const void *dwrite_unix_call_funcs[512], *dwrite_unix_call_wow64_funcs[512];
const void *secur32_unix_call_funcs[512], *secur32_unix_call_wow64_funcs[512];
const void *winegstreamer_unix_call_funcs[512], *winegstreamer_unix_call_wow64_funcs[512];
const void *dxmt_d3d9_unix_call_wow64_funcs[512], *dxmt_winemetal_unix_call_wow64_funcs[512];
volatile int g_madeira_srv_direct, g_madeira_srv_eco_follow, g_madeira_srv_fgetpath, g_madeira_srv_idle_us,
             g_madeira_srv_log_all, g_wineserver_should_stop;
int winios_mouse_routing_enabled(void) { return 0; }
/* The Windows-services thread's switches, from the launch environment. MADEIRA_SRV_DIRECT 1 or 2: listed requests are answered on
 * the asking thread instead of being handed to the services thread and back (two thread switches saved a request). */
#include <stdlib.h>
__attribute__((constructor)) static void srv_switches(void) {
  const char *v;
  if ((v = getenv("MADEIRA_SRV_DIRECT")) && *v) g_madeira_srv_direct = atoi(v);
  if ((v = getenv("MADEIRA_SRV_IDLE_US")) && *v) g_madeira_srv_idle_us = atoi(v);
  /* Every file the services thread opens is given its full name. The old way (realpath) walks the path folder by folder, about 2 ms
   * for a save file deep in the prefix against 0.02 ms for the open itself; asking the open file for its name is one call.
   * That made a 0.15 s frame out of every autosave (45 opens). MADEIRA_SRV_FGETPATH=0 puts the old way back. */
  g_madeira_srv_fgetpath = !((v = getenv("MADEIRA_SRV_FGETPATH")) && *v == '0');
}
__attribute__((weak)) double madeira_gpu_meter_busy_seconds(void) { return 0; }
__attribute__((weak)) unsigned long long madeira_gpu_meter_cmdbufs(void) { return 0; }
__attribute__((weak)) void madeira_gpu_meter_enable(int on) {}
#define STUB(n) __attribute__((weak)) long n(void) { static int said; if (!said++) fprintf(stderr, "[stub] " #n "\n"); return 0; }
STUB(madeira_vkbc_decode) STUB(madeira_wmt_released_class) STUB(wine_launched_process_did_exit)
STUB(fatal_error) STUB(wine_open_link_requested) STUB(wine_steam_run_requested)
void shader_compiler_missing(void) { fprintf(stderr, "[stub] the shader compiler (LLVM) is not in this build\n"); abort(); }
/* The graphics layer's optional extras: screen effects and pictures made up between frames. Off. */
int madeira_sfx_wanted(void) { return 0; }
int madeira_sfx_apply(void *cb, void *drawable) { return 0; }
int madeira_vframes_next(void *layer, int panel_hz, void **out) { return 0; }
int madeira_vframes_present(void *cb, void *drawable, double min_duration) { return 0; }
void madeira_vframes_committed(void *cb) {}
