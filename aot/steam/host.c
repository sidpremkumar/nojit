/* SPDX-License-Identifier: GPL-3.0-or-later
 * Runs Valve's own, unmodified Steam client inside the game's process, before the game's first
 * instruction. Built from Madeira Dock (aot/steam/dock, Copyright 2026 125hz), which does the
 * same as a separate program. An iPhone app without a JIT has one signed copy of each library's
 * code, so a second Windows process is not an option there.
 *
 * Sign-in and ownership are Dock's code (dock/session.c), unchanged: Valve's servers accept or
 * refuse the user's own sign-in, and Valve's client says whether the account owns the game. The
 * game's first instruction runs only after both said yes; anything else ends the process. The
 * game, its Steam wrapper and the client files are never changed.
 * Different from Dock: the game is already loaded here, so Valve's LaunchApp (which would start a
 * second process) is not called. */
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <bcrypt.h>
#include <stdio.h>
#include <string.h>
#include <wchar.h>
#include "dock/session.h"
#include "dock/launch.h"

typedef int (__cdecl *dbg_fn)(const char *);
static dbg_fn dbg;
static HANDLE ready;
static wchar_t client_dir[MAX_PATH], game_dir[MAX_PATH], start_dir[MAX_PATH];

/* Stage names and numbers only: no token, account name or Steam ID. */
static void event(const char *stage, int32_t value)
{
    char line[200];
    snprintf(line, sizeof line, "[steam] %s=%ld\n", stage, (long)value);
    if (dbg) dbg(line);
}
static uint64_t now_ms(void) { return GetTickCount64(); }
static void sleep_ms(uint32_t ms) { SleepEx(ms, TRUE); }
static const struct sh_observer observer = {now_ms, sleep_ms, event};

static BOOL set_dword(HKEY root, const wchar_t *path, REGSAM view, const wchar_t *name, DWORD v)
{
    HKEY k;
    if (RegCreateKeyExW(root, path, 0, NULL, 0, KEY_SET_VALUE | view, NULL, &k, NULL)) return FALSE;
    LSTATUS s = RegSetValueExW(k, name, 0, REG_DWORD, (BYTE *)&v, sizeof v);
    RegCloseKey(k);
    return !s;
}
static BOOL set_text(HKEY root, const wchar_t *path, const wchar_t *name, const wchar_t *v)
{
    HKEY k;
    if (RegCreateKeyExW(root, path, 0, NULL, 0, KEY_SET_VALUE, NULL, &k, NULL)) return FALSE;
    LSTATUS s = RegSetValueExW(k, name, 0, REG_SZ, (const BYTE *)v, (DWORD)(wcslen(v) + 1) * 2);
    RegCloseKey(k);
    return !s;
}

/* Which client this is; dock/client_layout.c lists the only builds it will drive. */
static const struct dock_client_layout *identify(const wchar_t *path, HANDLE *held)
{
    BCRYPT_ALG_HANDLE alg = NULL;
    BCRYPT_HASH_HANDLE hash = NULL;
    static unsigned char buf[1 << 16];
    unsigned char d[32];
    char hex[65];
    DWORD n = 0;
    BOOL ok = FALSE;
    /* Kept open without write sharing, so the file that was checked is the file that is loaded. */
    *held = CreateFileW(path, GENERIC_READ, FILE_SHARE_READ, NULL, OPEN_EXISTING, 0, NULL);
    if (*held == INVALID_HANDLE_VALUE) { event("client-file-missing", (int32_t)GetLastError()); return NULL; }
    if (!BCryptOpenAlgorithmProvider(&alg, BCRYPT_SHA256_ALGORITHM, NULL, 0) &&
        !BCryptCreateHash(alg, &hash, NULL, 0, NULL, 0, 0)) {
        while ((ok = ReadFile(*held, buf, sizeof buf, &n, NULL)) && n)
            if (BCryptHashData(hash, buf, n, 0)) { ok = FALSE; break; }
        ok = ok && !BCryptFinishHash(hash, d, sizeof d, 0);
    }
    if (hash) BCryptDestroyHash(hash);
    if (alg) BCryptCloseAlgorithmProvider(alg, 0);
    if (!ok) { event("client-hash-failed", 1); return NULL; }
    for (int i = 0; i < 32; i++) snprintf(hex + 2 * i, 3, "%02x", d[i]);
    const struct dock_client_layout *l = dock_client_layout(hex);
    event("client-build", l ? l->revision : 0);
    return l;
}

/* dock/session.c calls this after Valve's client signed in and listed the game as owned. */
typedef void *(__thiscall *get_manager_fn)(void *, int32_t, int32_t);
typedef int32_t (__thiscall *install_dir_fn)(void *, uint32_t, char *, uint32_t);
int sh_launch(HMODULE module, void *engine, void *client_user, const struct sh_api *api,
              const struct sh_observer *o, int32_t pipe, int32_t user, uint64_t steamid,
              uint32_t appid, const struct dock_client_layout *layout)
{
    (void)client_user;
    if (!dock_method_is((uintptr_t)module, engine, 43, layout->engine_manager)) return 40;
    void *manager = ((get_manager_fn)(*(void ***)engine)[43])(engine, user, pipe);
    if (!dock_method_is((uintptr_t)module, manager, 5, layout->install_dir)) return 40;
    /* Valve's client must name this game's folder as the one it has installed (as Dock does). */
    BOOL same = FALSE;
    for (int i = 0; i < 20 && !same; i++) {
        static char utf8[4096];
        static wchar_t raw[4096], full[4096];
        if (i) Sleep(500);
        int32_t n = ((install_dir_fn)(*(void ***)manager)[5])(manager, appid, utf8, sizeof utf8);
        if (n <= 0 || n >= (int32_t)sizeof utf8 || !MultiByteToWideChar(CP_UTF8, 0, utf8, -1, raw, 4096)) continue;
        DWORD c = GetFullPathNameW(raw, 4096, full, NULL);
        same = c && c < 4096 && !_wcsicmp(full, game_dir);
    }
    o->event("install-folder-matches", same);
    if (!same) return 41;

    /* Announce this process as the running Steam client, the way steam.exe does. */
    static const wchar_t active[] = L"Software\\Valve\\Steam\\ActiveProcess";
    wchar_t dll[MAX_PATH + 24], app[16];
    swprintf(dll, MAX_PATH + 24, L"%ls\\steamclient64.dll", client_dir);
    if (!set_dword(HKEY_CURRENT_USER, active, 0, L"pid", GetCurrentProcessId()) ||
        !set_dword(HKEY_CURRENT_USER, active, 0, L"ActiveUser", (DWORD)steamid) ||
        !set_text(HKEY_CURRENT_USER, active, L"SteamClientDll64", dll) ||
        !set_text(HKEY_CURRENT_USER, active, L"Universe", L"Public") ||
        !set_dword(HKEY_LOCAL_MACHINE, L"Software\\Valve\\Steam", KEY_WOW64_32KEY, L"SteamPID", GetCurrentProcessId()))
        return 42;
    /* What Steam sets for every game it starts. */
    swprintf(app, 16, L"%lu", (unsigned long)appid);
    SetEnvironmentVariableW(L"SteamAppId", app);
    SetEnvironmentVariableW(L"SteamGameId", app);
    SetEnvironmentVariableW(L"SteamPath", client_dir);
    SetCurrentDirectoryW(start_dir);
    o->event("game-may-start", 1);
    SetEvent(ready);

    for (;;) {      /* the client works through this while the game runs */
        struct sh_callback cb;
        for (int i = 0; i < 64 && api->get_callback(pipe, &cb); i++) api->free_callback(pipe);
        o->sleep_ms(50);
    }
}

/* Recording only: with C:\aot-harvest present (deleted on use), map every 64-bit library under the
 * game folder and then run one x64 instruction that has no signed code, which makes the recorder
 * translate everything loaded, so one run translates them all instead of one
 * library per run. Mapped as images only (no DllMain), so such a run is for recording, not playing. */
static int harvest(const wchar_t *dir)
{
    wchar_t path[1024];
    WIN32_FIND_DATAW f;
    int n = 0;
    if (swprintf(path, 1024, L"%ls\\*", dir) < 0) return 0;
    HANDLE h = FindFirstFileW(path, &f);
    if (h == INVALID_HANDLE_VALUE) return 0;
    do {
        const wchar_t *name = f.cFileName, *dot = wcsrchr(name, L'.');
        if (name[0] == L'.' || swprintf(path, 1024, L"%ls\\%ls", dir, name) < 0) continue;
        if (f.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) {
            if (_wcsicmp(name, L"swiftshader") && _wcsicmp(name, L"cef")) n += harvest(path);
        } else if (dot && !_wcsicmp(dot, L".dll") && _wcsicmp(name, L"libcef.dll") &&
                   _wcsicmp(name, L"d3dcompiler_47.dll") && _wcsicmp(name, L"d3d12core.dll")) {
            n += LoadLibraryExW(path, NULL, DONT_RESOLVE_DLL_REFERENCES) != NULL;
        }
    } while (FindNextFileW(h, &f));
    FindClose(h);
    return n;
}

static DWORD WINAPI host(void *unused)
{
    static wchar_t path[MAX_PATH + 24];
    HANDLE file;
    int r = -1;
    (void)unused;
    swprintf(path, MAX_PATH + 24, L"%ls\\steamclient64.dll", client_dir);
    const struct dock_client_layout *layout = identify(path, &file);
    if (!layout) return 30;
    SetCurrentDirectoryW(client_dir);
    if (DeleteFileW(L"C:\\aot-harvest")) {
        event("harvest-mapped", harvest(game_dir));
        unsigned char *ret = VirtualAlloc(NULL, 0x4000, MEM_COMMIT | MEM_RESERVE, PAGE_READWRITE);
        DWORD old;
        if (ret) *ret = 0xc3;                                   /* x64 "ret" */
        if (ret && VirtualProtect(ret, 0x4000, PAGE_EXECUTE_READ, &old)) ((void (*)(void))ret)();
    }
    event("client-load-begin", 0);
    HMODULE m = LoadLibraryExW(path, NULL, LOAD_LIBRARY_SEARCH_DLL_LOAD_DIR | LOAD_LIBRARY_SEARCH_SYSTEM32);
    if (!m) { event("client-load-failed", (int32_t)GetLastError()); return 21; }
    event("client-loaded", 1);
    struct sh_api api = {
        (void *)GetProcAddress(m, "Steam_CreateGlobalUser"), (void *)GetProcAddress(m, "Steam_ReleaseUser"),
        (void *)GetProcAddress(m, "Steam_BReleaseSteamPipe"), (void *)GetProcAddress(m, "Steam_BGetCallback"),
        (void *)GetProcAddress(m, "Steam_FreeLastCallback"), (void *)GetProcAddress(m, "Steam_BLoggedOn")};
    void *(__cdecl *factory)(const char *, int *) = (void *)GetProcAddress(m, "CreateInterface");
    if (!factory || !api.create_global_user || !api.release_user || !api.release_pipe ||
        !api.get_callback || !api.free_callback || !api.logged_on) return 22;
    void *client = factory("SteamClient021", &r);
    event("client-interface", client != NULL);
    void *engine = client ? factory("CLIENTENGINE_INTERFACE_VERSION005", &r) : NULL;
    event("client-engine", engine != NULL);
    if (!engine) return 23;
    return (DWORD)sh_session(m, engine, &api, &observer, layout);
}

/* Called by ntdll on the program's first thread, with every library ready and nothing of the
 * program run yet. Returning lets the program start. */
__declspec(dllexport) void __cdecl steam_host_start(void)
{
    wchar_t exe[MAX_PATH];
    DWORD n = GetEnvironmentVariableW(L"MADEIRA_STEAM_HOST_EXPECTED_INSTALL", game_dir, MAX_PATH), code = 0;
    dbg = (dbg_fn)GetProcAddress(GetModuleHandleW(L"ntdll.dll"), "__wine_dbg_output");
    if (!n || n >= MAX_PATH) return;
    if (!GetModuleFileNameW(NULL, exe, MAX_PATH) || _wcsnicmp(exe, game_dir, n) || exe[n] != L'\\') return;
    n = GetEnvironmentVariableW(L"MADEIRA_STEAM_HOST_CLIENT_DIR", client_dir, MAX_PATH);
    if (!n || n >= MAX_PATH) ExitProcess(20);
    GetCurrentDirectoryW(MAX_PATH, start_dir);
    event("host-start", (int32_t)GetCurrentProcessId());
    ready = CreateEventW(NULL, TRUE, FALSE, NULL);
    HANDLE t = CreateThread(NULL, 1 << 20, host, NULL, 0, NULL), both[2] = {ready, t};
    if (!ready || !t) ExitProcess(20);
    DWORD w = WaitForMultipleObjects(2, both, FALSE, 300000);
    if (w == WAIT_OBJECT_0) { CloseHandle(t); return; }
    if (w == WAIT_OBJECT_0 + 1) GetExitCodeThread(t, &code);
    event("host-ended-without-game", w == WAIT_TIMEOUT ? -1 : (int32_t)code);
    ExitProcess(200 + code);        /* never starts the game without Valve's yes; 200: client check only */
}

BOOL WINAPI DllMain(HINSTANCE i, DWORD why, void *r) { (void)r; if (why == DLL_PROCESS_ATTACH) DisableThreadLibraryCalls(i); return TRUE; }
