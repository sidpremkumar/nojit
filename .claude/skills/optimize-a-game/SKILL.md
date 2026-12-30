---
name: optimize-a-game
description: Use when a game already runs on the phone through this repository and the goal is more speed, less heat or fewer stutters. Says what to try in what order, what gave real gains for the first game and what gave nothing, and how to record new findings.
---

# Optimize a game

All numbers below are from the first game (Palworld, iPhone 16 Pro Max, Low settings, real
frames) and come from `docs/how-we-did-it.md`. They show the size of each effect there, not
a promise for another game. Measure with the `measure-performance` skill; follow
`safe-device-testing` on the phone.

Before trying anything, read `games/<id>/TRIED.md`: it lists every experiment for that game in time order, with how it
went. After every experiment, add a row to it, also when it gave nothing.

## 1. Find the limit first

Do not start by rewriting translated code. The first guess here was "translated code is
slow"; measuring showed the graphics chip 99% busy and the main game thread working about
a third of the time.

- The limit differs by scene. Quiet scenes: the graphics chip. Crowds: the main game
  thread (about 90% of one core).
- **The "graphics busy" number can mislead.** In the crowd it followed the frame time
  whatever the graphics settings were. A Metal recording settled it: the chip was idle 61%
  of the time. When the two disagree, make a recording.
- A quick check: switch all drawing off (`MADEIRA_BLANK`, see `aot/ios/clocks.py`). The
  first game then ran at 55–60 fps on a hot phone: the translated game could nearly keep up.
- Count work per frame (`aot/ios/perframe.py`), not only fps.

## 2. Wins that were real

Start-up and loading: rewrite uneven memory accesses at build time (`aot/record.py`,
`aot/ua.py`): first frame 42 → 9 s in the simulator. Join jumps before signing
(`aot/link.cpp`): menu 28 → 60 fps, start 77 → 29 s. Madeira's own switches (fast thread
sync, disk-backed memory, half-size textures): memory over 6 GB → 4.8 GB.

Graphics (when the chip is the limit):

| Change | Effect |
|---|---|
| Lighter distant ground | Graphics time about 81 → 59 ms with the timing tool on |
| Smaller picture (960 × 540) and TAA instead of TSR | 17.6 → 21.8 fps, rested |
| Simpler copies of heavy shapes | 21.8 → 24.4 fps, rested |
| Detail by size on screen | 24.4 → 25.2 fps; the processor was then the limit |
| Graphics memory from a pool | 26.8 → 32.0 fps, rested |
| 3D world at 60% size, text sharp | 32–35 → 43 fps in the quiet spot |
| Lighter effects (shading, reflections, glow, light rays) | 36.9 → 41.3 fps, 12 on/off switches in one run |
| Better triangle order | About 18% less time per corner in the main step; overall gain unclear |

Processor:

- Memory blocks reused, helpers on slower cores. Rested: none (32.0 vs 31.4 fps). Hot
  phone: 15.8 → 22.2 fps.
- Tracking notes only when needed. Crowd of 20x: the worst collapses (2.8 fps) were gone;
  best speed unchanged.
- 243 more uneven spots after first play: about 560 interruptions a frame → 1. Very likely
  the cause of a slow minute, not proven.
- Main game thread marked time-critical: on the fast cores all the time instead of three
  quarters. A few percent at most.
- A thread read the clock 5 million times a second; `MADEIRA_QPC_SPIN_RELIEF` makes it nap.
- Plain loads and stores (`aot/plain.c`, on by default, `PLAIN=0` turns it off). The
  translator emits "ordered" loads and stores (ldapur, stlur, ldapr, stlr) so threads see
  memory in x64's order. On Apple chips those cost the same as plain ones except when a value
  is stored and read straight back: the chip forwards a plain store for free, the ordered
  kind waits about 5 cycles (0.7 vs 2.0 ns in a test loop on a Mac). x64 code spills to the
  stack all the time. Swapping them at build time, about 33 million places: crowd on a hot
  16 Pro Max 25.5 → 28.8 and 28.0 fps, energy per frame 52 → 44 and 35 mJ. Lock-prefixed
  instructions keep their atomic translations. Three five-minute crowd runs without a crash;
  a game with hand-rolled lock-free code could still break, so try `PLAIN=0` first if
  threads misbehave.

## 3. Things that did nothing

Do not repeat these without a new reason:

- Resting the phone 20 minutes instead of 4. Telling iOS the app is a game.
- Raising the priority of busy helper threads (32.8 vs 32.8 ms over 18 pairs).
- Skipping hidden shapes (0.7 ms at best) or drawing them in simplest form (0.01 ms).
- Thinning leaves. Unreal's general "fewer animation updates" switch.
- Capping at 30, 20 or 15 fps to stay cool: steadier, but heated just as fast (see 6).
- Leaner translated code: 22% smaller, not faster in the crowd (inside the noise).
  Smaller code is not automatically faster code.
- A faster game clock (`aot/tsc.py`): −15% processor time in the capped calm world,
  unproven in the crowd. Not kept.
- Hand-tuned replacement loops: faster on the Mac, but one phone run was much slower
  (21.6 vs 31.1 fps), cause unknown. Possible per game; not included in this repository.

- Simplifying shapes three times harder (MESH_PIXELS 8): corners 106 → 76 million a second,
  same fps. In the hot crowd the graphics chip is not the limit: it reads "88% busy" only
  because it lowers its own clock. The main thread is (91–94% busy on a throttled fast core).
- Answering Windows-service requests on the asking thread (`MADEIRA_SRV_DIRECT=2`): three
  on/off runs in the crowd gave +1.5 ± 0.65, −5.7 ± 6.9 and −1.7 ± 2.6 ms a frame. Calm-world
  long frames 19 and 27 with it, 25 and 34 without. No crash, nothing proven; left off.

### Where the main thread's time goes (hot crowd, 16 Pro Max)

Measured with a 10-second processor recording (`xctrace`, Time Profiler) of the running game
and a sampler that reads the game thread's registers:

- 82% in translated code, 13.5% in Windows' own libraries, 4% in the kernel.
- About 16% of the thread is the lookup that turns a game address into translated code at
  indirect calls (5%), returns (10%) and jumps (1%).
- Half of the call lookups happen at places that always go to the same address.
  `aot/record.py` rewrites the places listed in `build/pg/direct.json` into a compare and a
  direct call, with the old lookup kept as the fallback (`DIRECT=0` turns it off). 24 places
  cover 92% of those samples. With it and "short addresses" (`PLAIN=7`: an address sum
  folded into the load or store after it) one crowd run gave 33.3 fps and 124 M
  main-thread instructions a frame, against 30.1 and 130 before. Same-build runs swing
  43–59 M cycles a frame, so that is a hint, not a proof. No crash in eight runs.
- Returns cannot be made cheaper in place; they need whole-function translation.

## 4. The game's own hidden settings

Scan the game's program file for setting names (`strings` on the exe, then filter for the
game's prefix, such as `pal.` for Palworld, and for engine prefixes like `r.` and `p.`).
Most were already on. Test each with on/off inside one run.

- Pal animation worked out every 3rd or 4th frame: **+1.9 to +3.1 fps in the crowd**, about
  45 million fewer instructions a frame. Rates 2, 6 and 8 showed little.
- Cloth physics off, bouncy-part physics off: about +1 fps each alone.
- **Single results did not add up.** All stacked, over 7 on/off pairs: +0.6 to +1.1 fps,
  +1.7 with fancy lighting off too. Always test the stack, not only the parts.

Settings reach the game through its ini files and through `MADEIRA_CVARS`; see
`aot/menu/GameSettings.swift` and `aot/ios/look.sh`. The default `MADEIRA_CVARS` of a
game is `DEFAULT_CVARS` in `games/<id>/game.env`. A shipping build may ignore some.

## 5. Frame generation, and its catch

MetalFX builds one frame between each pair of real ones: 30 real + 30 made-up, about 60 shown.

- **Controls still respond like 30**, perhaps slightly slower. Processor work is not reduced.
- The overlay's FPS counts made-up frames. Always say "real" or "shown".
- A rate locked to a round number (it locked to exactly 20) points at the presentation
  path, not speed. There, one game frame held two of the screen's three buffers.
- `ENV='{"MADEIRA_FRAMEGEN":"0"}'` measures without it.

## 6. Heat

Heat is the long-run limit: iOS cuts the fast cores from about 3.9 to 1.3 GHz. Energy
savings can show nothing on a rested phone and a lot on a hot one. Measure energy per
frame (`perframe.py`) and read the `[heat]` lines.

A long rest does not buy much. After 25 minutes of rest, the crowd ran at 44–49 fps for
about 40 seconds, then iOS said "hot" and it settled near 29. The whole phone draws 6–9 W
in play (`build/pg-dl/power.sh` style: `idevicediagnostics ioregentry AppleSmartBattery`,
key `SystemLoad`, in mW). Charging was not the cause (battery full, not charging).

What makes the heat (16 Pro Max, crowd, standing still, night of 29–30 Dec 2026; the
phone with only the app's heat screen open draws 0.68 W):

- **The two fast cores, whenever they are used at all.** Cap 30: 6.4–6.5 W, hot. Cap 20:
  6.1 W. Cap 15: 5.7–5.9 W, still hot. A lower cap does not help: the fast cores just
  burst at 3.8–4.0 GHz for a shorter part of each frame.
- **Not the graphics chip.** With drawing switched off inside a run (`MADEIRA_BLANK`) at
  cap 30: 5.7 W, against 5.8 W with drawing on (chip 5% against 90% busy). "88% busy" is
  the chip running at a low clock, not the chip working hard. Lower resolution or lighter
  effects will not cool the phone.
- **Everything on the four low-power cores** (`MADEIRA_THREAD_QOS='*=utility'`): 3.1–3.7 W
  and iOS says "cool", but only 14–17 fps. Mixes (main thread fast, rest slow, and so on)
  all land at 5.6–6.7 W with fewer fps than plain default: no mix was worth it.
- The power governor (`MADEIRA_POWER_GOV_MW=900`) changed nothing: 6.3 W.

In a normal world (not the crowd) cool mode already gives about 31 fps at 4.1 W on the
16 Pro Max, phone cool. In cool mode the frame rate follows the total instructions per
frame over all threads (iOS hands out about 2.9 of the 4 low-power cores), so game
settings that cut work count directly: Pal animation every 3rd frame took the crowd from
417 to 347 million instructions and 17.7 to 20.1 fps. Things that did nothing in cool
mode: Game Mode off, helper threads at a lower class, hot code packed together
(`HOT=` in `aot/record.py`), leaving out block markers (`MARK=0`, halves the clock iOS
gives; reason unknown).

So for hours of cool play the path is a "cool mode" on the low-power cores, where every
bit less processor work per frame is more fps, plus in-between frames. Xcode's Power
Profiler gives empty tables while the phone is on a cable: do not spend time on it.

## 7. First-visit stutters

Found for the first game: its autosave (every 30 s) makes 20–40 file calls on the main
thread at 1.5–2.5 ms each, one 70–90 ms frame each time. Not fixed yet. Shaders were ruled
out (no new shaders or pipelines in the long frames).

Larger drops when entering new areas are still open for the first game; the write-up does
not prove a cause. Candidates are shaders compiled on first use and code reached for the
first time. Measure before choosing, and add the cause here when found.

## 7b. Stutters, sound and wrong pictures found on 2026-12-29

- **Log every long frame with its cause** (`MADEIRA_HITCH_MS=60`): each `[hitch]` line says how long, new shaders and textures, waits on the
  Windows-services thread, and the main thread's file calls by kind. Put them on a timeline: a long frame that comes back at a fixed
  period is one cause. Palworld had one every 30 s, its autosave.
- **File opens were 80 times slower than iOS itself.** iOS opens a file in 0.02 ms; an open through the Windows layer took 2 ms. The services
  thread named every opened file with `realpath`, which walks the path folder by folder. One call on the open file does the same
  (`MADEIRA_SRV_FGETPATH`, now on by default in `aot/wine/gfx_stubs.c`): 2 ms became 0.3 to 0.5 ms and the autosave frame went from about 190 ms
  to about 100 ms (iPhone 16 Pro Max, calm world). `MADEIRA_FS_BENCH=1` prints what iOS itself needs for each kind of file call.
  Still slow: folder listings, about 3 ms each.
- **Answering service requests on the asking thread (`MADEIRA_SRV_DIRECT=2`) did not make file opens faster.** The time was in the work, not the hand-off.
- **No sound with the silent switch on:** the app has to ask iOS for the "playback" kind of sound session (`aot/ios/gfx_app.mm`). The game's
  sound was reaching the phone all along; the log's `[ios_audio] ... peak=` shows whether a stream carries sound.
- **Black ground in a ring around the player, on a phone with more memory:** textures are made without their sharpest level to save memory
  (`d3d11.mipClampBC=1`). When the game moves a texture to a bigger size, the copy of the missing level leaves a level empty. The log counts
  them: `[bc-stream] ... lost=`. An 8 GB phone lost 3 in a minute, a 12 GB phone 330. Phones with 10 GB and more now keep every level
  (about 700 MB more memory). `MADEIRA_MIP_CLAMP=0|1` decides for a test.
- **More graphics on a faster phone:** at 960 x 540 the picture scale (60 to 100 %) and light extras cost nothing in the crowd, because the
  main thread is the limit. 1280 x 720 at full scale made the graphics chip the limit (89 % busy, 27 fps against 40).
- **Did nothing:** smaller physics search groups (`p.AABBMaxChildrenInLeaf=40`, three pairs of runs, no difference).
- **Two phones at once:** give each its own working folder (`WORK=...` for `bench.sh`); run a batch as one script, never as jobs that wait with
  `pgrep -f` on a name that is in their own command line.

## 8. What we would try next

**Whole-function translation** (untested). Code is translated block by block today, with
bookkeeping at block edges. `aot/translate.cpp` is the early whole-program translator from
the proof stage. For scale: 60 real frames needs 16.7 ms a frame, and graphics alone took
22–26 ms in a normal scene.

## Add what you learn

These skills are meant to be updated. When a new finding is **measured**:

1. Append it to the right section above, in one line: what changed, effect, conditions.
2. Append it to the game's `games/<id>/README.md` with numbers and conditions: device,
   settings, heat state, single run or on/off inside one run, how many pairs.
3. Mark findings from another game with the game's name, so nobody reads them as general.
4. Unmeasured ideas go under "What we would try next", marked untested.
5. No game files, translated code, art or private ids in either file.

**Native versions of hot Windows functions (`aot/quick.S`, `aot/quick.py`).** A game calls a few Windows functions millions of times a second (thread-local reads, lock enter and leave, memcpy, memset, reader-writer locks). Each call leaves the translated code for the system library and comes back through the dispatcher, which costs far more than the function. A short native version in front of the translated entry handles the common case in the translated code's own registers and jumps to the real function for the rest. For the first game this cut those trips from 6.7 to about 1.5 million a second and gave 4% speed and 7% processor energy in a crowd, measured with an on/off test inside one run (`QUICK_AB=1`). To find the next candidates, record a hot list (`MADEIRA_HOTSCAN=1`, `aot/ios/hotscan.py`) and name the system-library entries in it; ignore the share of calls that block (Sleep, waits), the scanner overstates those. Test every new routine on the Mac against the real function before it goes on a phone.
