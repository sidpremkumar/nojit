# Palworld on iPhone Duo: handoff

Written 2026-12-24 for a new Claude Code session. Labels: **[verified]** = read in a repo or its docs, **[reported]** = web source, **[estimate]** = judgement, not measured.

## Goal

Run Palworld locally on the owner's iPhone Duo (no streaming), then make it as fast as possible.

**Current plan:** get the Steam (Windows) version into a world with Madeira, measure it, then optimize. A native port from the Mac build is better in theory but may be blocked (see "Native port").

## What we have

- iPhone Duo: A20 Pro, 6-core CPU (2 super + 4 efficiency), 7-core GPU. RAM is listed as 12 GB by Notebookcheck; Apple doesn't publish it. iOS version not confirmed yet.
- Apple Developer account
- Palworld on Steam. The Mac App Store version is **not** bought.
- Apple silicon MacBook Pro

## Status

Nothing has been installed or run yet. No measurements exist.

## Boundaries

- Personal use, with the owner's own copy. Don't distribute game files or a patched game.
- Don't decrypt an encrypted App Store binary, or fake or remove receipt or DRM checks. If the work needs that, stop that route.

## Route A: Madeira (do this first)

Repo: https://github.com/willfaust/Madeira (read at commit `4658df3`)

How it works [verified]:

- **FEX-Emu** translates x86-64 to ARM64 at run time
- **Wine** (ARM64EC, so Wine itself is native) provides Windows
- **DXMT** maps Direct3D 9/10/11 to Metal
- **madeira-d3d12** maps Direct3D 12 to Metal, converting DXIL with Apple's Metal Shader Converter
- Steam games start through Valve's own client, with a real licence check

Palworld evidence [verified]:

- `app/Madeira/run-status.json`: Steam app `1623730`, iPhone, tier `startsOnly`, build `0.2.225`. "Its window opened at 60 FPS; the record is only seconds long." Marked for retest.
- **No proof of a menu, world load or gameplay.**
- Palworld is in the test games for `MADEIRA_D3D11_GETDATA_PARK`.
- Satisfactory (Epic copy, also Unreal) is listed as `runsWithFixes`.

### Install

1. At developer.apple.com, create an **explicit** App ID (not a wildcard) with:
   - `com.apple.developer.kernel.increased-memory-limit`
   - `com.apple.developer.kernel.extended-virtual-addressing`
2. Register the Duo and create a development profile for that App ID.
3. Download the IPA from Madeira's releases. Prefer 0.2.225 or newer; the Palworld test may have used a non-public build.
4. Re-sign with that profile, **keeping both entitlements**, and install. Nested frameworks and the JIT helper extension need signing too.
5. Turn on Developer Mode. Install LocalDevVPN.
6. In Madeira, set up JIT. **In-app** pairing needs iOS 27 or later; otherwise use a pairing file or StikDebug. See `docs/JIT.md`.
7. Check that **JIT** and **Memory+** are both green in Settings.
8. Back up Palworld saves (Madeira syncs with Steam Cloud).
9. Sign in to Steam. QR code avoids typing the password into Madeira.
10. Install Palworld and start a **new single-player world** at the lowest settings. Stay off public servers.

### Baseline to record

Use the same spot in the same new world every time.

- Furthest point reached: window, menu, world
- Direct3D version in use
- FPS and frame time, first minute and after 15 minutes
- Peak memory, and whether iOS killed the app
- Thermal state
- Madeira's log

## Optimization order

Change one thing at a time and compare with the baseline. Find out first whether CPU, GPU or memory is the limit. Expectation [estimate]: CPU translation and Pal/base simulation, then memory and heat.

**1. World settings:** lower Pal spawn rate and the number of working Pals per base; keep bases few and small.

**2. Unreal config:** `%LOCALAPPDATA%/Pal/Saved/Config/Windows/Engine.ini`. Untested starting point; a shipping build may ignore some lines.

```ini
[SystemSettings]
r.Streaming.PoolSize=800
r.ShadowQuality=0
r.ViewDistanceScale=0.5
foliage.DensityScale=0.3
grass.DensityScale=0
r.VolumetricFog=0
r.DynamicGlobalIlluminationMethod=0
r.ReflectionMethod=0
```

**3. Madeira settings** (check exact syntax in `docs/madeira.cfg.example`):

- MetalFX upscaling at 2x, and a 30 fps cap
- `env.MADEIRA_D3D11_GETDATA_PARK = 2` (Direct3D 11 only; marked risky)
- `env.FEX_DISKCACHE = 1` keeps translated code between runs (marked risky)
- Compare Direct3D 11 and 12 if Palworld allows it
- Frame generation adds input lag and doesn't reduce CPU load

**4. Madeira source:**

- Profile on the device with Xcode Instruments
- Improve FEX for Palworld's hottest translated blocks
- Move some worker threads to efficiency cores (CyPort does this for heat)
- Fix slow or missing DirectX paths
- Hybrid ahead-of-time idea: record hot code during play, optimize it offline, and fall back to live translation

Note: Madeira's README says not to send changes from its forks upstream to FEX-Emu, which doesn't accept AI-generated code.

## Native port

### From the Mac build (best option, may be blocked)

Reference: https://github.com/Thijs2004/CyPort (MIT, read at commit `56c4c4d`). It runs Cyberpunk 2077's Mac build on iOS, and its Steam 2.5.0 version was tested on an iPhone Duo.

How CyPort works [verified]:

- `tools/ios_retarget.py`: changes the Mach-O platform from macOS to iOS, redirects Mac-only frameworks to a shim, and reroutes some libSystem imports
- `shim/MacShim.m` (about 9,000 lines): AppKit window, input and display classes on top of UIKit, plus IOKit and CoreAudio stubs
- Engine patches: shrinks 16/32/64 GB pools to 8 GB, and handles the watchdog
- Uses about 5-5.5 GB in gameplay; about 30 fps at low settings with MetalFX on an iPhone 16 Pro Max

For Palworld:

- **Probably reusable:** retargeting, UIKit startup, touch and controller input, entitlements
- **Needs redoing:** all engine patches, and any AppKit APIs Unreal uses that the shim lacks

**Blockers:**

1. CyPort's README says Cyberpunk's **App Store binary is encrypted**. The Mac App Store is the only place we found Palworld for Mac. Whether Palworld's binary is encrypted is unknown.
2. Receipt validation may fail on the phone. Receipts are tied to the Mac and the bundle ID. Unknown whether Palworld checks.

**Don't buy the Mac version just for this.** If the owner gets it anyway, check first, without modifying it:

```sh
otool -l "<path to executable>" | grep -A5 LC_ENCRYPTION_INFO
otool -L "<path to executable>"
```

A nonzero `cryptid` means encrypted: stop this route. An unencrypted Mac build from another store would reopen it.

### Ruled out

- **nxnative:** needs a Switch game, and Palworld has no Switch version.
- **Full static recompilation from x86:** indirect calls, x86 memory ordering, and still needing Wine and a DirectX layer make it impractical.
- **Real Unreal port:** needs Pocketpair's source and project files.

## Decision points

| Result | Next step |
|---|---|
| Crashes before the menu | Read the log, try the other Direct3D version, search Madeira issues |
| Killed with no crash log | Likely memory: check Memory+, then lower the texture pool |
| Loads a world but slow | Profile, then follow the optimization order |
| Playable, but large bases are slow | World settings first, then FEX work |

## First tasks for the new session

1. Confirm the Duo's iOS version and which developer team to use.
2. Check Madeira's latest release and issues for Palworld news.
3. Write a script that re-signs the IPA with both entitlements and installs it on the Duo. Verify with `codesign -d --entitlements -`.
4. Help the owner reach the first launch, then record the baseline.

## Sources

- https://github.com/willfaust/Madeira
- https://github.com/Thijs2004/CyPort
- https://nxnative.org/ios-ipa/
- https://portedgames.com/gta-5-iphone/
- https://www.apple.com/iphone-duo/specs/
- https://www.notebookcheck.net/Apple-iPhone-Duo-Reviews-and-Specs.1399329.0.html
