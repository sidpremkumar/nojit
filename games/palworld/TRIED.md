# Palworld: everything we tried

This file lists every try to make Palworld on the iPhone faster, cooler or smoother, oldest first, with how it went.
Its job: nothing gets tried twice by mistake.

**Rule: add a row for every experiment, also when it gave nothing or failed.** Add it the same day, at the end of
the right date section. Never invent a number. If none was written down, write "no number recorded".

How to read it:

- Numbers are real frames per second (fps) unless a row says otherwise.
- "16 PM" is the iPhone 16 Pro Max. `docs/bench.tsv` has no column for the phone. The write-up says the runs of
  27 and 28 Dec were on the 16 PM. From 29 Dec two phones ran tests at once; where the record does not say which, the
  row says so.
- "Row" names in backticks are test names in `docs/bench.tsv`. That table says what was measured, not what was
  changed. Where the write-up or the skills do not explain a test name, the row says "unclear from the record".
- Two runs of the same build can differ by up to 15%. A single run with a small difference proves nothing.
- Worlds: "normal" = normal number of Pals. "crowd" = 3 times the wild Pals. "busy" = 6 times. "herd" = 20 times.
- Low settings everywhere unless a row says otherwise.

Sources: `docs/bench.tsv`, `docs/how-we-did-it.md`, `docs/handoff.md`, `README.md`, the two skills
(`optimize-a-game`, `measure-performance`), the commit messages, and the headers of `aot/plain.c`, `aot/link.cpp`,
`aot/record.py`, `aot/faster.py`.

## 24–26 Dec: before the speed tests

| What was tried | Result (numbers, device, settings, heat) | Verdict | Where |
|---|---|---|---|
| Madeira with JIT (translate while playing), memory tuning | Duo: world from about 1 fps to about 20 fps walking. 55–60 fps for the first seconds, then iOS cut the processor's power | Dropped. JIT needs a debugger and a VPN on iOS 27. Showed that heat would be the real limit | `docs/how-we-did-it.md` section 1 |
| Native port from the Mac build | Not started. The Mac build may be encrypted and tied to a receipt | Dropped before trying | `docs/handoff.md` |
| nxnative, a real Unreal port | Ruled out on paper: no Switch version, no source | Dropped before trying | `docs/handoff.md` |
| Translate ahead of time on the Mac, sign, run with no JIT | Works from launch into the world. Checked against the original: 99.92% of 78,638 runs matched | Kept. It is the whole project | `aot/` |
| Comparison program on the Mac with no limits (25 Dec) | Grew to about 9 GB and the Mac crashed | Dropped. Now only through a guard with time and memory limits | `aot/guard.py` |
| Rewrite uneven memory accesses at build time (26 Dec) | Simulator: first frame 42 → 9 s. Detours in a test run 6.5 million → 10 | Kept | `aot/record.py`, `aot/ua.py` |
| Read all jump tables from the game files | Found 10,859 missing places in one sweep, instead of one per 4-minute round | Kept | `aot/tables.py` |
| Load every library once to record its code | One pass recorded 229,000 pieces, about as much as 350 normal rounds | Kept | `aot-harvest` file, `README.md` |
| Start without the built-in browser | No fps number recorded. The browser holds more code than the game | Kept | `GAME_ARGS="-nocef"` in `game.env` |
| Running `pc-build.sh` directly | Left out about 80 libraries. Two hours lost | Dead end. Build only through `aot/ios/game.sh` | `README.md` |

## 27 Dec: start-up, then graphics

All 16 PM, Low. "Rested" = the phone cooled before the run. One run each unless the row says otherwise.

| What was tried | Result (numbers, device, settings, heat) | Verdict | Where |
|---|---|---|---|
| Join jumps between translated pieces before signing | Menu 28 → 60 fps. Start 77 → 29 s (later 19 s). Character screen 1.4 → 5.5 fps. World on High 1.6 → about 9 fps, partly other changes | Kept | `aot/link.cpp` |
| Madeira's own switches: fast thread sync, disk-backed memory, half-size textures | Memory in the world from over 6 GB to 4.8 GB. Without them iOS closed the app | Kept | `README.md` |
| First crowd runs, back to back | `crowd` 17.8, then `crowd-long` 14.5 seven minutes later, same build | Lesson: heat changes the number. Tests now wait for a cool phone | `aot/ios/bench.sh` |
| `dx-low` | 14.3 fps, crowd, memory 4963 MB | Unclear from the record what was changed | `docs/bench.tsv` |
| Lighter distant ground | `ground-rested` 17.6 fps, normal world, rested. Graphics time about 81 → 59 ms with the timing tool on | Kept | `r.LandscapeLOD...=0.3` settings |
| Smaller picture (960 × 540) and TAA instead of TSR | `small-rested` 21.8 against 17.6, rested | Kept | `SCREEN_W`, `SCREEN_H` in `game.env` |
| Simpler copies of heavy shapes | `shapes-rested` 24.4 against 21.8, rested. On/off inside one run: saves 3.80 ± 0.85 ms of graphics time a frame | Kept | graphics layer, `MESH_PIXELS` |
| `park-rested` | 23.5 fps, normal, rested | Unclear from the record | `docs/bench.tsv` |
| Rest the phone 20 minutes instead of 4 | `cool20` 20.1, slower than the 24.4 before it | Dropped. A long rest buys nothing | `COOL` in `bench.sh` |
| Detail by size on screen | `lod-rested` 25.2 against 24.4. Points drawn 281 → 109 million a second. The processor was now the limit | Kept | `MESH_PIXELS=3` in `game.env` |
| **iOS Game Mode switched ON** (two keys in the app's Info.plist) | `gamemode` 20.7 fps (slowest 5%: 18.5), normal, rested, one run. The run before it, `lod-rested`, gave 25.2 at the same spot and settings | No gain shown in its one run. Left on anyway; it has stayed on since. See "Game Mode history" below | `GCSupportsGameMode`, `LSSupportsGameMode` in `aot/ios/pc-build.sh` |
| Game Mode on, plus helper threads on the slower cores | `gamemode-qos` 26.8 (slowest 5%: 22.6), 8 minutes after `gamemode`. Work per frame 505 → 433 million instructions, energy 50.7 → 40.7 mJ | Kept (the helper part) | `THREAD_QOS` in `game.env` |
| Graphics memory from a pool | `small-buffers` 32.0 against 26.8, rested. Memory 4285 → 3892 MB | Kept | graphics layer |
| Memory blocks reused, helpers kept on slower cores | `keep-qos` 31.4 against 32.0, rested: no gain. On a hot phone 15.8 → 22.2 fps | Kept (helps when hot) | graphics layer |
| `walk-crowd`, then `sw-base1`, `sw-merge`, `sw-skip`, `sw-depth`, `sw-base2` | 29.8, then 28.2, 28.5, 26.1, 29.0, 27.4, crowd, after a walk | Unclear from the record what the three switches were. No clear difference from the two base runs | `docs/bench.tsv` |
| A shortcut for the ground | 33.3 fps (likely row `start-rested`), but it drew a brown slope over a river | Dropped. Lesson: check the picture, not only the number | `docs/how-we-did-it.md` section 6 |
| `ab-light`, `ab-full` | 25.7 and 27.3, normal | Unclear from the record | `docs/bench.tsv` |
| Thinning leaves | `leaf-off1` 24.7, `leaf-max` 25.0, `leaf-12` 26.3, `leaf-off2` 23.6. Only 9 of 235 heavy shapes were loose pieces | Dropped, nothing | graphics layer |
| Ground corrected, first design | `slope-ground` 28.6, `slope-shapes` 21.6 (slowest 5%: 12.6) | Cost speed. Replaced by the next row | graphics layer |
| Ground corrected, second design | `fit-walk` 34.5, `fit-rested` 28.1, `free-walk` 36.5, `free-rested` 30.4. On/off inside one run: new ground against full detail saves 3.94 ± 0.87 ms a frame | Kept. Got most of the speed back | graphics layer |
| Parts of the drawing switched off, to see what costs | `parts` 22.6 | A measuring run, not a play number | `docs/make_graphs.py` |
| On/off runs for ground and shapes | `ab-ground` 29.9, `ab-plain` 31.3, `ab-shapes` 28.8 | See the two savings above | `MADEIRA_AB` |
| `top` | 30.7, normal | Unclear from the record | `docs/bench.tsv` |
| Raise or lower the priority of helper threads | `qos-fore` 32.5, `qos-init` 27.5, `qos-enc` 29.7, `qos-init2` 28.9. Paired test: 32.8 against 32.8 ms a frame over 18 pairs | Dropped, nothing | `MADEIRA_THREAD_QOS` |
| `rt-off1`, `rt-on1`, `rt-off2`, `rt-on2` | 29.3, 28.3, 29.2, 29.7 | Unclear from the record what "rt" switched. No difference | `docs/bench.tsv` |
| Buffer reuse | `ab-reuse` 30.2, `reuse` 28.0. On/off: saves 0.03 ± 0.16 ms a frame | Nothing | graphics layer |
| Very small 3D picture (25%) | `pw-tiny` 30.9, memory 4519 MB | No gain | `r.ScreenPercentage=25` |
| `pw-gov` | 28.8 | Unclear from the record (the name suggests a power governor) | `docs/bench.tsv` |
| All drawing switched off | `blank` 44.6 in that run. Elsewhere: 55–60 fps on a hot phone | A check, not a setting. The translated game can nearly keep up | `MADEIRA_BLANK` |
| Kinds of drawing switched off one at a time | `kinds` 33.4, slowed by iOS 5 times | A measuring run. No number per kind recorded | `MADEIRA_KINDS` |
| `res-960`, `split`, `r480a`, `r540a`, `r480b`, `cv` | 35.6, 34.6, 31.7 (854 × 480), 33.2 (960 × 540), 37.1 (854 × 480), 35.3 | 480 against 540: unclear, the two 480 runs differ more than the sizes do. 960 × 540 kept. `split` and `cv`: unclear from the record | `docs/bench.tsv` |
| 3D world at 60% size, text and menus sharp | `live60` 42.7 against 32–35 in the quiet spot. Saves 5–6 ms of graphics time | Kept | `r.ScreenPercentage=60` in `game.env` |
| `try1`, `comptry`, `fieldtry` | 33.1, 36.3, 31.6 | Unclear from the record | `docs/bench.tsv` |
| Crowd world at 60%, different spots | `crowd60` 44.3, `spot-near` 34.9, `field100` 29.0, `field60` 31.5, `fieldkinds` 34.2. One run (57.9) is marked INVALID: the character died | Shows how much the spot matters | `docs/bench.tsv` |
| Size limit for simpler shapes, 3 against 1 | `px3` 30.9, `px1` 34.3, crowd, slowed by iOS 4 and 2 times | Unclear. 3 is the default today | `MESH_PIXELS` |
| Lighter Pals | `pals` 33.6. On/off: saves 0.81 ± 0.32 ms a frame, with few Pals on screen | Small | graphics layer |
| Lighter effects (shading, reflections, glow, light rays) | 36.9 → 41.3 fps, switched 12 times in one run. On/off: 2.62 ± 0.25 ms | Kept | `DEFAULT_CVARS` in `game.env` |
| `best`, `geo` | 33.6, 32.4, crowd | Unclear from the record | `docs/bench.tsv` |
| Better triangle order | `ord1` 32.6, `ord0` 29.5. About 18% less time per corner in the main step | Kept. Overall gain unclear | graphics layer |
| Skipping hidden shapes | `hidden` 36.8, `early` 31.6, `hid` 31.6. On/off: at best 0.69 ± 0.38 ms a frame | Dropped, nothing | graphics layer |
| Drawing hidden shapes in simplest form | On/off: 0.01 ± 0.35 ms a frame | Dropped, nothing | graphics layer |
| `names`, `skip` | 30.4, 30.6, crowd | Unclear from the record | `docs/bench.tsv` |
| Worlds with 20 times the Pals | `herd` 8.5, `swarm20` 7.0, `crowd20` 2.8, `few20` 8.0, `all20` 4.6, `proof20` 8.5. Graphics chip only 17% busy | The processor is the limit there | `aot/save/` |
| Tracking notes only when needed | At 20 times: one copy function went from 88% to about 2% of its thread. Best speed stayed near 8 fps, the collapses to 2.8 were gone | Kept | graphics layer |
| Worlds with 6 and 3 times the Pals | `swarm6` 22.4, `crowd6` 23.8, `few3` 35.0, `all3` 29.0, `proof3` 31.3 | Baselines | `aot/save/` |

## 28 Dec: frame generation, crowds, leaner code

16 PM, Low, unless the row says otherwise.

| What was tried | Result (numbers, device, settings, heat) | Verdict | Where |
|---|---|---|---|
| Frame generation (one made-up frame between two real ones), first version | `fgon` 20.0, `fg30` 20.0, `even` 20.0: locked to exactly 20 real fps. `fgoff` 33.1, `fgfree` 30.1 | Bug: one game frame held two of the screen's three buffers | graphics layer |
| Frame generation fixed: one buffer a frame, a helper shows the second picture 1/60 s later | `helper` 29.9, `long` 29.9, `clean` 30.0, `pad` 29.9, `play` 29.9. 12,000 made for 12,000 frames, none late. Held 5 minutes on a hot phone | Kept. Controls still respond like 30. Processor work is not reduced | `MADEIRA_FRAMEGEN` |
| Cap at 30 fps to stay cool | `cap30` 29.4, `nocap` 31.1, crowd, both slowed by iOS 4 times | Dropped for heat: steadier, but heated just as fast | `docs/how-we-did-it.md` section 6 |
| `parts2` | 33.5, crowd | A measuring run with parts switched off | `docs/make_graphs.py` |
| `fast`, `fastlook`, `fastdef` | 38.7, 33.4, 33.7, crowd, slowed by iOS 3, 8 and 5 times | Unclear from the record | `docs/bench.tsv` |
| `pals1`, `pals2`, `pals3` | 34.4, 33.2, 34.4, busy | Unclear from the record. Not play numbers | `docs/make_graphs.py` |
| Busy and normal meadow, baselines | `moves` 27.0, `moves2` 29.7, `meet-busy` 27.4, `meet-normal` 40.9, `pm-busy` 32.2, `pm-normal` 43.1, `long-normal` 41.5 over 4 minutes (fell to 35 in the last 30 s) | Baselines | `docs/bench.tsv` |
| Unreal's general "fewer animation updates" switch | `uro` 29.7, busy, slowed by iOS 5 times | Dropped, no gain | setting, not kept |
| High settings | `hi-control` 19.8, `hi-field` 22.2 (distance shadows off), `hi-shadow` 21.9 (softer shadows off), `hi-fixed` 21.4 | Distance-shadow effect switched off because far trees were black. About 21 fps on High | `r.DistanceFieldAO=0`, `r.HeightFieldShadowing=0` in `game.env` |
| `rowchest`, `rowwood`, `rowparts`, `rowback` | 45.2, 42.5, 42.2, 45.1, normal | Unclear from the record | `docs/bench.tsv` |
| Bases | `base` 52.3 (770 pieces), `town-normal` 43.8 (1,991 pieces), `town-busy` 31.9 (same, 6 times the Pals) | Baselines. Walls hide the scenery | `aot/save/` |
| 243 more uneven memory spots rewritten after the first play session | `ua-old` 29.4 (slowest 5%: 27.8), `ua-new` 29.9 (30.0). Interruptions about 560 a frame → 1. `menus` 30.0, `chop` 29.8 | Kept. Very likely the cause of a slow minute at 17–26 fps, not proven | `aot/record.py` |
| Hand-written loops in front of two busy game loops, plus a low-power wait | 1.6 to 2.8 times faster on the Mac. On the phone 21.6 fps (row `fs-busy1`) against 31.1 (`fs-busy0`), with 64% more instructions a frame. `fs-calm0` 29.6 | Dropped from this repository. Cause unknown; the scene also differed | `aot/faster.py`, `FASTER=0` |
| Leaner translated code (fewer jumps and padding, shorter instructions) | Busiest code 22% smaller. `lean-busy` 28.3 against 31.1. `lean-calm` 29.9 with 243 against 302 million instructions. `lean-busy2` 29.2, `lean-prof` 23.9 (a profiling run) | Not faster. Open | `aot/record.py` |
| Leaner code, second pass: no pause check where a call returns, no unread marker before calls | Pause checks 6.5 → 2.2 million. Crowd 29.8 fps and 126 ms of processor time a frame against 29.1 and 132 | Kept as "no worse". Inside the noise | `unasked()` in `aot/record.py` |
| A faster game clock (counter made to look 64 times faster) | Calm, capped world: 69 against 81 ms of processor time a frame. Crowd: 27.2 (likely row `n4-busy`) against 29.8, one run. `n4-calm` 30.0, `n5-s6` 27.6, `n6-s0` 30.0: unclear which setting each was | Dropped. Nothing shown in the crowd | `aot/tsc.py` |
| Thread priorities again | `q-init` 29.8, `q-rt` 31.1, `q-def` 26.5, `q-rt2` 27.0, `q-bg` 29.8, `rt-prof` 28.5, busy | Helpers: nothing. Main game thread as time-critical: on the fast cores all the time instead of three quarters. A few percent at most. Kept | `THREAD_QOS="Background*=utility;GameThread=realtime"` in `game.env` |
| `gfx3`, `gfx4`, `gpu1`, `cpu1` | 25.0, 23.1, 24.4, 27.1, busy | Unclear from the record. Probably recording runs | `docs/bench.tsv` |
| Metal recording in the crowd | Graphics chip idle 61% of the time | Finding: in a crowd the main game thread is the limit, not the graphics chip | `docs/how-we-did-it.md` section 6 |
| The game's own switch: Pal animation every 3rd or 4th frame | +1.9 to +3.1 fps in the crowd, about 45 million fewer instructions a frame, on/off inside one run. Rates 2, 6 and 8 showed little. Rows `pal1` 26.6, `pal2` 27.1 are likely these runs | Kept as a menu choice, off by default | `pal.CustomURO`, `aot/menu/GameSettings.swift` |
| Cloth physics off, bouncy-part physics off | About +1 fps each alone | Not kept as defaults | game settings |
| Fancy lighting and reflections off | +1.5 fps in one test, +0.7 in another | Not a default | game settings |
| All of the above stacked | +0.6 to +1.1 fps over 7 on/off pairs, +1.7 with fancy lighting off too. `all1` 30.5 | The single gains did not add up | `docs/how-we-did-it.md` section 6 |
| A thread read the clock 5 million times a second | Made to nap. No fps number recorded | Kept | `MADEIRA_QPC_SPIN_RELIEF` |
| Log every long frame with its cause | `hitch1` to `hitch11`: 29.7 to 30.0, calm world. Found one 70–90 ms frame every 30 s: the autosave makes 20–40 file calls on the main thread. Shaders ruled out | Kept as a tool | `MADEIRA_HITCH_MS=60` |
| Plain loads and stores instead of ordered ones, about 33 million places | Hot crowd: 25.5 → 28.8 and 28.0 fps, energy per frame 52 → 44 and 35 mJ. Rows `crowdA` 26.4, `crowdB` 28.3, `crowdB2` 27.9 are likely these runs. Three five-minute crowd runs, no crash | Kept, on by default | `aot/plain.c`, `PLAIN=0` turns it off, commit 080de3c |
| Long rest before the crowd | `crowdCold` 30.2. After 25 minutes of rest: 44–49 fps for about 40 s, then iOS said "hot" and it settled near 29 | A long rest does not buy much | `optimize-a-game` section 6 |
| `gputry1`, `gputry2`, `crowdL`, `pt1` | 32.7, 31.5, 27.8, 31.4, busy | Unclear from the record | `docs/bench.tsv` |
| Simplify shapes three times harder | `shapes8` 27.4. Corners 106 → 76 million a second, same fps | Dropped. The graphics chip is not the limit in the hot crowd | `MESH_PIXELS=8` |
| Processor recording of the hot crowd | `profc1` 23.7 while recording. Main thread: 82% translated code, 13.5% Windows libraries, 4% kernel. About 16% is the lookup from game address to translated code: calls 5%, returns 10%, jumps 1% | Finding | `xctrace`, `aot/ios/profile.py`, `aot/ios/hot.py` |
| Short addresses: an address sum folded into the load or store after it | `fold1` 30.1 | Kept in the build. See the next row | `PLAIN=7` in `aot/plain.c`, commit afe2c82 |
| Direct calls at call places that always go to the same address | `sites1` 26.7 (the counting run). With direct calls and short addresses: `direct6` 33.3 fps and 124 million main-thread instructions a frame, against 30.1 and 130 before. 24 places cover 92% of the samples. No crash in eight runs | Kept. A hint, not a proof: same-build runs swing 43–59 million cycles a frame | `direct_calls()` in `aot/record.py`, `DIRECT=0` turns it off |
| Answer Windows-service requests on the asking thread | Three on/off crowd runs (`abdirect1` 30.6, `abdirect2` 29.8, `abdirect3` 30.2): +1.5 ± 0.65, −5.7 ± 6.9 and −1.7 ± 2.6 ms a frame. No crash | Left off, nothing proven | `MADEIRA_SRV_DIRECT=2` |

## 29 Dec (until evening): stutters, sound, wrong pictures, a second phone

Two phones ran at once this day. The table does not say which phone a row is from.

| What was tried | Result (numbers, device, settings, heat) | Verdict | Where |
|---|---|---|---|
| Service requests on the asking thread, calm world | `hsA` to `hsD` all 30.0. Long frames 19 and 27 with it, 25 and 34 without | Nothing proven. Left off | `MADEIRA_SRV_DIRECT=2` |
| `duo9`, `duoq1` | 32.0 and 32.6, busy | Unclear from the record (the names suggest the Duo) | `docs/bench.tsv` |
| `abthr2`, `abthr3`, `abrt1`, `abrt2`, `abrt3`, `res1`, `phys1` | 24.9, 26.0, 30.5, 34.0, 33.8, 37.1, 26.8, busy | Unclear from the record | `docs/bench.tsv` |
| Smaller physics search groups | `physA` 32.3 against `physB` 22.3, then `pa1` 29.0 / `pb1` 29.6, `pa2` 31.9 / `pb2` 27.5, `pa3` 28.9 / `pb3` 30.4 | Dropped. Three pairs, no difference | `p.AABBMaxChildrenInLeaf=40` |
| Graphics extras off one group at a time, at 960 × 540, busy world | `dA` 37.6 and `dB` 36.7 (nothing changed), `dC` 41.3 (shadows off), `dD` 35.9 (shadow maps tiny), `dE` 39.6 (ambient shading off), `dF` 32.2 (fancy lighting, reflections, fog off), `dG` 34.0 (decals, virtual textures off), `dH` 28.2 (Medium groups). Phone unclear from the record | No clear gain: all inside the run-to-run swing. In the crowd the main thread is the limit | `MADEIRA_CVARS` |
| `dS`, `dN`, `dO`, `dT`, `dU`, `kf` (twice), `s16`, `aud1` | 33.5, 31.4, 38.4, 42.6 (slowest 5%: 24.6), 37.1, 31.6 and 40.5, 28.1, 32.1, busy | Unclear from the record | `docs/bench.tsv` |
| Name opened files with one call instead of walking the path | An open 2 ms → 0.3–0.5 ms (iOS itself: 0.02 ms). Autosave frame about 190 → about 100 ms, 16 PM, calm world. Rows `hf1` to `hf8`: 29.8 to 30.0. `hf9` 26.0, `hq1` 30.0: unclear | Kept, on by default. Folder listings are still slow, about 3 ms each | `MADEIRA_SRV_FGETPATH` in `aot/wine/gfx_stubs.c`, commit 78abe98 |
| Service requests on the asking thread, for file opens | Did not make opens faster. The time was in the work, not the hand-off | Dropped | `MADEIRA_SRV_DIRECT=2` |
| Ask iOS for the "playback" sound session | Sound now plays with the silent switch on | Kept | `aot/ios/gfx_app.mm` |
| Keep every texture level on phones with 10 GB and more | Black ground ring gone. An 8 GB phone lost 3 textures in a minute, a 12 GB phone 330. Costs about 700 MB more memory | Kept | `MADEIRA_MIP_CLAMP=0\|1` |
| Bigger pictures on the faster phone | `q540` 40.6 (960 × 540), `q720` 23.6 (1280 × 720, Medium groups), `q1080` 17.9 (1920 × 1080), `r720` 27.4 (1280 × 720, Low). At 720 the graphics chip was the limit, 89% busy | 960 × 540 kept. At that size the picture scale (60 to 100%) and light extras cost nothing in the crowd | `gus.ResolutionSizeX/Y` |
| `fs1`, `fs2` | 29.9 and 29.9, normal, slowed by iOS 9 and 7 times | Unclear from the record (perhaps the file-call timing, `MADEIRA_FS_BENCH=1`) | `docs/bench.tsv` |
| `par1`, `gpu1`, `da1`, `db1`, `da2` | 30.8, 30.4, 41.8, 30.1, 28.3, busy. `db1` used 5164 MB | Unclear from the record | `docs/bench.tsv` |

## 29–30 Dec: heat and power

Two fps numbers exist for these runs. The ones in the rows below come from the frame counter in the game's log over the last part of the run. The bench table (`docs/bench.tsv`) counts over its own window and can differ by a few fps. Watts are for the whole phone, read from its battery gauge.

16 PM unless noted, crowd scene (busy world), standing still, in-between frames (frame generation) off.
Watts are for the whole phone, read from the battery gauge. Heat is what iOS reported.
Where a bench row is named, it is the likely match by time and name; the bench script measures a different
stretch of the run, so its fps can differ from the number in the result.

| What was tried | Result (numbers, device, settings, heat) | Verdict | Where |
|---|---|---|---|
| Four graphics groups in the game's menu at 2 instead of 0 | Duo, warm: 25.8 against 28.6 fps. 17% more processor work per frame. Graphics chip no busier. (Bench rows `g2` 26.2 and `g0` 27.8) | Costs processor, not graphics chip | `sg.AntiAliasingQuality`, `sg.GlobalIlluminationQuality`, `sg.ReflectionQuality`, `sg.PostProcessQuality` |
| Memory-count log lines only once per 10 s | Log half the size | Kept | `DXMT_CENSUS_THROTTLE` in `aot/ios/gfx_app.mm` |
| Test-world guard: tests refuse to press anything unless the test world's row is found | Works. Reason: a test once opened the owner's real save | Kept | `games/palworld/worldrow.py` |
| Processor profile at about 40 fps (bench row `p1` 39.8) | Flat. Busiest game function: 6% of the main thread. By thread: main 22%, two foreground workers 27%, background workers 13%, RHI 12%, graphics encode 9%, render 8% | No single function worth rewriting by hand | `aot/ios/hot.py`, `aot/ios/profile.py` |
| Share of bookkeeping in the samples of translated code | Lookups at returns and calls 18%, block marker 14%, pause check 10%. On the main thread 27 / 15 / 10%. Inflated by sampling skid | Finding. Led to the `MARK=0` test below | `aot/ios/hot.py` |
| Whole-phone power, uncapped | 6.1 W at 38.9 fps, hot (bench row `w-base` 35.1) | Baseline | battery gauge |
| Resolution 30% | 6.2 W (bench row `w-sp30` 32.0) | No gain | picture scale |
| Resolution 100% | 6.1 W (bench row `w-sp100` 30.6) | No gain | picture scale |
| Cap 20 fps | 6.2 W, warm (bench row `w-cap20` 20.0) | No gain. Resolution and caps do not lower power | frame cap |
| Cap 30 fps, default priorities | 6.4–6.5 W, 29.9 fps, hot, two runs (bench rows `c30` 29.9, `c30b` 29.9) | No gain | frame cap |
| Cap 30, every thread on the low-power cores | 3.6 W, 13.8 fps, cool (bench row `c30e` 12.9) | Cool but far too slow | `MADEIRA_THREAD_QOS "*=utility"` |
| Cap 30, power governor at 900 mW | 6.3 W, 29.8 fps, hot (bench row `c30g` 29.8) | No gain | `MADEIRA_POWER_GOV_MW=900` |
| Cap 30, only the main thread on fast cores, rest low-power | 5.9 W, 18.6 fps, warm (bench row `e1` 22.4) | Too slow, hardly cooler | `MADEIRA_THREAD_QOS` |
| Cap 30, main + render on fast cores | 6.5 W, 26.2 fps, hot (bench row `e2` 28.7) | No gain | `MADEIRA_THREAD_QOS` |
| Cap 30, main + render + RHI on fast cores | 6.7 W, 22.4 fps, hot (bench row `e3` 27.2) | No gain | `MADEIRA_THREAD_QOS` |
| Cap 30, no realtime priority | 6.6 W, 29.8 fps, hot (bench row `f1` 29.8) | No gain | `MADEIRA_THREAD_QOS "*=default"` |
| Cap 30, all threads user-initiated | 6.4 W, 29.6 fps, hot (bench row `f2` 29.6) | No gain | `MADEIRA_THREAD_QOS "*=user-initiated"` |
| Cap 30, main thread user-initiated, rest low-power | 5.6 W, 19.9 fps, warm (bench row `f3` 23.0) | Too slow | `MADEIRA_THREAD_QOS` |
| Cap 30, main thread default, rest low-power | 5.7 W, 14.4 fps, warm (bench row `f4` 22.8) | Too slow. Realtime priority is not the cause of the heat; no mix gives 30 fps and cool | `MADEIRA_THREAD_QOS` |
| Bench row `f5` | 16.7 fps | Unclear from the record which mix this was | `docs/bench.tsv` |
| Drawing switched off for 80 s at a time, cap 30 | About 5.7 W with drawing off (graphics chip 5% busy), about 5.8 W with drawing on (90% busy). (Bench rows `w-blank` 49.4, `b80` 42.1, `b30` 29.9) | The graphics chip costs almost no power. The heat is on the processor side | `MADEIRA_BLANK=170 MADEIRA_BLANK_SECS=80` |
| Base: app open, no game | 0.7 W | Baseline | battery gauge |
| Cap 20, no realtime priority | 6.1 W, 19.7 fps, warm (bench row `g1` 19.7) | No gain | `*=default` |
| Cap 15, no realtime priority | 5.9 W, 14.8 fps, hot (bench row `g2` 14.8) | No gain | `*=default` |
| Cap 15, default priorities | 5.7 W, 15.0 fps, hot (bench row `g3` 15.0) | No gain | frame cap |
| Cap 20, all threads on low-power cores | 3.1 W, 15.5 fps, cool (bench row `g4` 17.1) | Cool but slow. As soon as the two fast cores run at all, the phone draws 5.6–6.5 W; halving the frame rate does not lower it | `*=utility` |
| Per-thread log at 15 fps | iOS runs the fast cores in short bursts at 3.8–4.0 GHz. It clamps "utility" threads on the low-power cores to 1.4 GHz (2.4 GHz otherwise) | Finding | `aot/ios/clocks.py` |
| Low-power cores only, uncapped | 3.7 W, 16.8 fps, cool (bench row `h1` 17.3) | Cool but slow | `*=utility` |
| Same, with lighter settings (shadows off, view distance 0.6, less foliage, no grass) | 3.6 W, 16.4 fps. One run, interrupted by the Mac sleeping (bench row `h2` 29.6, slowest 5%: 14.0) | Lighter settings did not help | game settings |
| Xcode "Power Profiler" over the cable | Records nothing while the phone charges. Bench rows `pp1` to `pp4` (29.6 to 29.9) are likely these runs | Dead end | Xcode |
| App built without iOS Game Mode (16 Pro Max, crowd, standing, framegen off) | Cap 30: 6.38 W, 29.9 fps (with Game Mode: 6.42 W). Cap 15: 6.06 W, 15.0 fps (with: 5.65–5.85 W). No cap: 6.40 W, 39.6 fps, hot. All on low-power cores: 3.50 W, 15.8 fps, cool (with: 3.70 W, 16.8 fps). One run each | Did nothing: Game Mode is not what heats the phone | `GAME_MODE=0` build switch in `aot/ios/pc-build.sh`; runs n30, n15, nu, nut |
| Low-power cores plus in-between frames, no Game Mode | 3.77 W, cool, 15.3 real fps (same as without in-between frames: 15.8). Not looked at by eye yet | Cool, but the real frame rate is too low to feel good | run nfg |
| Build that leaves out the per-entry block marker (24 million markers gone; 16 Pro Max, crowd, standing, no Game Mode) | No cap: 35.0 fps against 39.6 without it (both hot, one run each). Low-power cores only, three runs, one on a rested cool phone: 6.4–8.8 fps, 2.2–2.5 W, against 15.8 and 16.1 fps, 3.5–3.8 W on the normal build. With the marker gone iOS ran the low-power cores at 0.9 GHz instead of 2.4; why is not known | Worse. Dropped; not worth building the safe version | `MARK=0`, `unmarked()` in `aot/record.py`; runs mu, mut, mut2, mut3 against nu, nut, nut3 |
| Looked at who is busy in the cool (low-power cores) run | At about 16 fps no thread is maxed out: main thread busy 66% of the time, the four low-power cores about 40% idle. Frame about 78 ms with the main thread working 50–55 ms of it. Server round trips per frame double (136 against 68 on fast cores) | Finding. Something makes the main thread wait; next step is a counter for what | `build/pg-dl/xpt.py`, `[hitch]` and `[xp-api]` lines of run nut |
| Counter for what the main thread waits on (`[gt-wait]` lines), cool mode and fast mode | Cool mode: locks, handle waits and yields together are only about 60 ms per second. But about 5 threads want to run while iOS gives them about 2.9 of the 4 low-power cores (`run` against `cpu` in the `[xp]` lines), so the main thread queues for a core. Plain cool runs today: 15.8, 16.1, 17.0, 18.0, 19.6 fps at 3.3–3.8 W | Finding. The wait is for a core, not for a lock | `IOS_GTW` in `wine/dlls/ntdll/unix/sync.c` (recompile `obj/sync.o` the way `build/ntdll-unix/build.sh` does; `game.sh` only links it); runs gwut, gwu |
| Cool mode with helper threads below the main thread | Background workers at the lowest class: 19.7 fps, 3.02 W (main thread on a core 81% of the time, up from 66–68%). Foreground workers too: 17.7 fps, 3.76 W. Plain cool run right after: 18.0 fps, 3.46 W. One run each, all cool | Did nothing clear: inside the 16–20 fps spread of plain runs. The main thread's own work (about 40 ms a frame on a low-power core) caps cool mode near 25 fps | `MADEIRA_THREAD_QOS='Background*=background;*=utility'`; runs bgw, fgw, ut2 |
| Looked at what returns from functions cost, before building a cheaper way | About 8 instructions and one table read per return; my estimate is about 10% of the main thread, and a cheaper way could save about half of that. The cores run the translated code at 1.0 instructions per cycle on low-power cores and 1.56 on fast ones, which is low | Not built: about 5% at best for days of risky work | `[fex-stats]`, `[xp]` IPC in runs gwut, gwu |
| Scanner for which translated blocks run during play | 29,264 blocks ran in a 3.5 minute crowd run, of about 1.8 million; about 4,100 cover 99% of the time. Their code is about 40 MB | Finding. The hot code is a small share, but still far bigger than the processor's fast memory | `MADEIRA_HOTSCAN=1` (`ios_hotscan_main` in `build/ntdll-unix/server_ios.c`), `aot/ios/hotscan.py`; run hs1 |
| Hot code packed together at the front of each code file | Fast mode 38.4 fps (before: 38.0 and 40.7), cool mode 18.9 fps (before: 16–19.6). Instructions per cycle unchanged (1.58 and 0.96). One run each | Did nothing. Where the code sits is not the limit; how much code there is per frame is | `HOT=build/pg/hot.txt` in `aot/record.py` `layout()`; runs hotu, hotut |
| Game settings in cool mode, crowd (16 Pro Max, standing, phone cool, one run each) | Plain: 17.7 fps, 417 million instructions a frame. Pal animation every 3rd frame with cloth and bouncy-part physics off: 20.1 fps, 347 million. Parallel ticks and animation (`tick.AllowAsyncTickDispatch`, `tick.AllowAsyncTickCleanup`, `tick.DoAsyncEndOfFrameTasks`, `a.ForceParallelAnimUpdate`, `pal.AsyncMovement=1`, which was 2): 20.1 fps, 365 million. Both: 19.0 fps, 394 million. Plain runs today range 374–452 million | Pal animation setting: small real gain, about +2 fps. Parallel settings: not certain. In cool mode fps follows total instructions a frame over all threads; iOS gives about 2.9 of 4 low-power cores | `MADEIRA_CVARS`; runs cbase, cpals, cpar, cboth |
| **Cool mode in a normal world** (16 Pro Max, quiet spot `near`, standing, Low, 60% size, in-between frames off) | 30.9 fps at 4.13 W; with the Pal animation setting 31.0 fps at 4.13 W. About 211 million instructions a frame, half the crowd's. iOS said cool throughout. A third run asking for in-between frames: 31.4 real fps, 4.47 W, but the log does not show whether they were really on | **Works: about 30 real fps without heating** in a normal world. The crowd (18–20 fps) is the worst case | `MADEIRA_THREAD_QOS='*=utility'`, `W=normal`; runs wn, wnp, wnfg |
| Scanner fixed to count running threads only; top pieces named (16 Pro Max, crowd, fast mode) | Half the busy time is in 27 blocks, 75% in 218, 90% in 1,148. By module: game 76%, kernelbase 11%, ntdll 8%, ucrtbase 4%. Named entries: WaitForSingleObject 6.4%, RtlEnterCriticalSection 4.6%, memcpy 2.7%, SetThreadPriority 2.3%, RtlLeaveCriticalSection 1.3%, SetEvent 1.1%, SRW locks 1.7%, TlsGetValue 0.8%, SwitchToThread 0.6%, memset 0.65%. Game block exe+0x5687c10 (takes a lock, then spins with `pause` until a flag clears) 5.9%; all blocks with a spin 7.6%. The most fought-over lock is the game's own at exe+0x92cf990 | Finding. About a fifth of busy time is locks and hand-offs, but in many small slices | `MADEIRA_HOTSCAN=1`, `aot/ios/hotscan.py`; run hs1, list `build/pg/hot2.txt` |
| Spin waits give up their core: each translated `pause` calls the system's yield | Fast mode 34.5 and 35.3 fps against 38–41 before; 446 and 470 million instructions a frame against 316–368. Cool mode 17.2 fps (no change). The other spin block went from 1.4% to 14% of busy time | Worse. The spins are short waits, and a system call each time costs more than spinning. Left in as `SPIN=1`, off by default | `spins()` and `spin_island()` in `aot/record.py`; runs sp1, sp2, sp2c |
| Answering repeated same-priority requests without a server trip | Of 260,000 SetThreadPriority calls only 25 were a thread setting its own priority, so nothing was answered locally | Did nothing as built: the game sets other threads' priority through handles | `MADEIRA_PRIO_CACHE=1` in `build/ntdll-unix/thread_ios.c` |
| iOS Low Power Mode on (user switched it on), fast mode, crowd, 16 Pro Max | No cap: 21.9 fps, 3.23 W. Cap 30: 22.1 fps, 3.22 W. iOS held the fast cores at 1.3 GHz and the low-power cores at 1.8 GHz; the main thread ran about half on fast cores. 28 mJ a frame against 31–36 in cool mode and 37–39 in fast mode. Phone cool. One run each | Cooler and a little faster than cool mode in the crowd (22 against 16–20 fps, fewer watts), but far from fast mode's 38–41. The clamp is too hard to give 30–40 fps in a crowd | runs lpu, lp30. A normal-world run failed to start (phone had locked) |
| Low Power Mode on, normal world, spot near, 16 Pro Max | 29.9 fps, 3.50 W, phone cool, 13.4 mJ a frame, graphics chip 66% busy. Same spot in cool mode: 30.9 fps, 4.13 W. One run | Same frame rate as cool mode for about 15% less power. Not known whether 29.9 is a limit iOS sets in this mode or just where it lands | run lpn |
| Native versions of five hot Windows functions in front of their translated entries: TlsGetValue, RtlEnterCriticalSection, RtlLeaveCriticalSection, memcpy/memmove, memset (common case only, the rest goes to the real function). Checked on the Mac with 600,000 random cases | Trips from translated code into the system libraries fell from 6.7 million to 1.4 million a second. Share of busy time: TlsGetValue 0.77 -> 0.10%, lock enter 4.56 -> 2.91%, lock leave 1.30 -> 1.02%, memcpy 2.67 -> 1.35%, memset 0.65 -> 0.30%. No crash in two crowd runs. Low Power Mode was still on, so frame rate compares only with the Low Power Mode runs: 23.8 and 22.6 fps against 21.9 and 22.1 before; 3.25–3.41 W | Works. Frame-rate gain is small and within noise so far; not yet measured in fast mode | `aot/quick.S`, `aot/quick.py`, on by default, `QUICK=0` builds without; runs qk1, qk2 |
| The same build in fast mode, Low Power Mode off, crowd, two runs | 35.3 and 33.8 fps, 6.21 and 5.63 W, 336 and 337 million instructions a frame, 37–38 mJ a frame; iOS said the phone was hot at both. Earlier normal-build runs: 38–41 fps, 316–368 million instructions, 37–39 mJ. Graphics chip 89–90% busy at about 25 ms a frame | No gain that can be told from noise, and the hot phone spoils the frame rate. In the fast-mode crowd the graphics chip is the limit, so less processor work cannot raise the frame rate there. Needs an on/off test inside one run to measure | runs qk3, qk4. Three reader-writer lock versions written and Mac-tested, not yet on the phone |
| On/off test inside one run for the native versions, now eight (reader-writer lock acquire shared, release shared, acquire exclusive added); 30 pairs of 4 s off, 4 s on; 16 Pro Max | Crowd, fast mode: frame time 30.52 -> 29.30 ms (4.0% +- 1.2), instructions 361 -> 345 million (4.4%), processor energy 36.5 -> 33.8 mJ a frame (7.3%). Crowd, cool mode: frame time 5.9% +- 2.1 better; instructions and energy not certain (that run was slow overall, 7.5 fps). Normal world, fast mode, 42.5 fps: frame time 1.8% +- 0.7, instructions 3.7%, energy 4.4%. Phone hot or warm in all three; both sides of each pair share that heat | Real gain: about 4% speed and 7% processor energy in the crowd, about 2% and 4% in a normal world. Kept, on by default | `QUICK_AB=1` at build, then `MADEIRA_AB=threads` with `MADEIRA_QUICK_AB=1`; switch in `madeira_tq_side` (thread_ios.c); runs ab1, ab2, ab3 |
| Cheaper yield: seven of eight SwitchToThread calls pause briefly in place, the eighth goes to the system; on/off test, 30 pairs, three runs (crowd, crowd, normal world) | Frame time -1.9% +- 3.4, -0.5% +- 1.1, +0.2% +- 0.7; instructions +0.8%, -0.4%, +0.3%. All 'not certain' | Does nothing. Left in `aot/quick.S` as `swt`, not built unless `QUICK` names it | runs sw1, sw2, sw3 |
| Copy and fill native for any size (was up to 1 KB), 64 bytes a turn | In the same build; not measured on its own. No crash in three runs | Kept | `aot/quick.S` |
| Game setting `TaskGraph.UseDynamicPrioritization=0` (workers stop changing their priority for every task), crowd, fast mode | Priority calls fell from about 440,000 to about 20,000 in a run, yields from about 10,000 to 1,300 a second. Frame rate 32.2 fps against 41.1 without, but that run was on a hot phone and the other on a warm one, so no verdict yet | Open: the calls are gone, the effect on speed needs clean runs | run sw2 against sw1 |
| The same setting, four crowd runs with 10-minute rests (off, normal, normal, off), fast mode | Off: 39.9 and 38.5 fps, 324 and 350 million instructions, 37.6 and 40.1 mJ a frame. Normal: 40.4 and 38.3 fps, 313 and 331 million, 36.8 and 39.1 mJ. iOS said hot at every start | Does nothing for speed or energy, though it removes the calls. Not made a default | runs dp1–dp4 |
| Kinds of drawing left out one at a time, crowd, fast mode, 16 Pro Max (two runs) | Everything drawn: about 22 ms of graphics time a frame, 38–41 fps. Nothing drawn: 2.4 ms, 59 fps. Without the main colour pass 17.1 ms; other colour passes 18.9; compute 19.6; depth passes 22.7; all pixel work 19.3; ground, single shapes, repeated shapes: within 1 ms. Leaving out shadow passes doubles graphics time (40 ms, 22 fps), so that switch cannot measure them | No single kind of drawing holds the time. The 'graphics time' number follows the frame time (about 90% of it in every fast run), so it does not show a graphics limit | `MADEIRA_KINDS`, runs gk1, gk2 |
| Twelve shadow and detail settings flipped inside one run, crowd, fast mode: shadows off, one shadow cascade, shadow radius threshold 0.1, shadow distance 0.4, shadow maps 512, static shape detail distance 3, skeleton detail bias 2, view distance 0.5, foliage 0.2 with no grass, foliage detail distance 0.2, picture size 30%, shadow caching | None moves frame rate or graphics time beyond the swing between 'normal' turns (31.7–37.2 fps). `r.ShadowQuality` was already 0 on Low | The graphics chip is not the limit in fast mode after all; none of these is worth changing | `MADEIRA_CVARS_TRY`, run gt1 |
| Looked at clocks and power in today's fast runs | The main game thread sits on a fast core 83–88% of the time, and iOS runs the fast cores at only 1.5–1.8 GHz there (3.9 GHz in runs where little else was on them). Processor power in the crowd is about 1.5 W in almost every run (frame rate times energy per frame: 1.49, 1.50, 1.49, 1.50, 1.54 W in the last five), whatever was changed | Finding, not yet proven: in fast mode iOS holds the processor to a power budget, so frame rate is that budget divided by energy per frame. Energy per frame is the number to optimise. Fits the native-versions result (7% less energy, 4% more speed) | `build/pg-dl/xpt.py`, `[xp]` lines |
| Test of the power-budget idea: one or two extra threads that only count, switched on and off inside a run (30 pairs each), crowd, fast mode, phone hot | One burner: energy per frame +12%, frame time +6.0% +- 0.9, process power 1.36 -> 1.44 W. Two burners: energy +21%, frame time +8.7% +- 1.0, power 1.31 -> 1.46 W | Half true. It is not a hard budget, but about half of any extra energy comes back as lost frame rate. Rule of thumb for fast mode: X% less processor energy per frame gives about X/2 % more frames (the native versions fit: 7% and 4%) | `MADEIRA_BURN=N` with `MADEIRA_AB=threads` (thread_ios.c); runs bn1, bn2 |
| Research: Apple's talk on CPU job scheduling for games, and the `com.apple.developer.sustained-execution` permission | Apple says busy waits lock a fast core and stop other threads being promoted to it, and a yield drops the thread's priority for up to 10 ms; wait on a signal instead. Sustained execution (iOS 17+) tells iOS to hold one steady performance level instead of bursts | Leads: make the game's spin loops wait in low power; try the permission. The signing profile does not grant it yet (needs the capability switched on for the app ID in the developer account); the build adds it by itself once the profile has it | `aot/ios/pc-build.sh` |
| Spin loops of the game wait in low power (`wfe`) instead of spinning (1,071 places), on/off inside one run, 30 pairs each | Crowd, fast mode: frame time 1.9% +- 0.7 better, energy per frame 2.3% +- 0.9 less, instructions 2.5% less. Normal world: nothing (-0.1% +- 0.5). Cool mode: nothing certain | Small real gain in the crowd only | `SPIN=wfe` (or `SPIN=wfe-ab` with the switch) in `aot/record.py`; runs wf1, wf2, wf3 |
| Capped at 30 fps two ways (the game's own `t.MaxFPS=30`, and the display layer's `MADEIRA_FPS_CAP=30` that sleeps), crowd and normal world, fast mode, phone hot | Crowd: 53.5 and 51.8 mJ per frame, 1.61 and 1.55 W processor, phone 6.6 and 6.4 W. Normal world: 48.5 and 50.0 mJ, 1.45 and 1.50 W, phone 6.0 W. Uncapped the same normal world gave 45 fps for 22.7 mJ per frame, 1.04 W, phone 5.9 W | Capping saves nothing, with either limiter: the same instructions per frame cost twice the energy, because with spare time iOS runs the fast cores at 3.3 GHz instead of 1.8. The game's limiter does spin (8,500 yields a second) but that is not the cause | runs c30, cp1 to cp4 |
| Capped at 30, normal world: half the picture size; and cool mode | Half size: phone 6.29 W, processor 1.45 W (no change). Cool mode: 21.3 fps, phone 3.64 W, processor 0.33 W, low-power cores held at 1.4 GHz | Picture size does not lower phone power either. Two runs with drawing switched off (`MADEIRA_BLANK`) did not engage and are void | runs g1 to g4 |
| Each game thread tells iOS it values power over speed (Mach throughput and latency tier 3) while staying on the fast cores | iOS accepts the call. Capped 30, normal world: fast cores still 3.8 GHz, 1.58 W processor, phone 6.9 W. On/off in the crowd, 30 pairs: 0.8% +- 0.6 frame time, 0.7% energy, not certain. A tier 5 run failed to start | Nothing: iOS does not lower the clock for it | `MADEIRA_TPUT`, `MADEIRA_TPUT_B` (thread_ios.c); runs t1, t3 |
| Frame deadlines: the presenting thread, then also the main game thread, join a work interval (the kind audio apps use) and tell iOS each picture is due in 33 ms. Capped 30 | iOS accepts all of it. Normal world: fast cores 3.2 to 3.5 GHz, 1.43 and 1.53 W processor, phone 5.8 and 6.4 W. Crowd: 1.67 W, 6.4 W. Same as without. Joining every thread: the game does not start | Nothing. With the wish test above: no hint an app can give makes iOS run the fast cores slower. Only Low Power Mode (the user's switch) does, and possibly the sustained-execution permission (untested, needs the developer account) | `MADEIRA_WG=33`, `MADEIRA_WG_ALL=1` (server_ios.c, thread_ios.c); runs w1, w4, w5 |
| Low-power spin wait made the default | 2% in the crowd, no harm in three runs | Kept, on by default (`SPIN=0` for none) | `aot/record.py` |
| 30 minutes standing in a normal world, fast mode, uncapped, 16 Pro Max on the cable, started cool | Minute 5: 53.6 fps, 1.38 W processor. 10: 48.6. 15: 42.5. 20: 39.7. 25: 39.3. 30: 39.0 fps at 0.72 W processor, phone about 5.0 W, iOS says hot | It settles: about 39 fps holds once hot (iOS cuts processor power by half and stops there). First long-session number | run long1 |
| The same 30 minutes in the crowd | Minute 5: 40.7 fps, 1.44 W processor. 10: 34.1. 15: 31.9. 20: 32.4. 25: 30.7. 30: 30.1 fps at 1.01 W, phone about 5.3 W, hot | Holds about 30 fps in the worst place after half an hour; still drifting down slowly | run long2 |
| Measured how wasteful the translated game code is, before starting a smarter translator (Mac only, no phone run): the 18,279 blocks of the crowd scan `hot4.txt`, weighted by how often each ran, compared with the game's original instructions | About 3.9 phone instructions per game instruction. Game code is 72% of busy time, system libraries 27%. The plain work inside functions is translated well (about 1.8 for 1 in the functions read by hand). The waste sits at calls and returns: about 25–30 instructions for a call and its return. Share of game instructions (static count): address lookups at returns and pointer calls 9.8%, block marker 5.1%, pause check 4.5%, flag work before returns 1.8%, 3-instruction address constants 11.6%. The translator's own return shortcut is switched off on iOS by Madeira, but switching it on would save about 1 instruction per call, not more | Finding. A smarter translator can remove at most about 15% of game instructions (marker, pause check at function starts, dead flag work, shorter constants), which is about 5–10% of frame time. Not a big jump. No valid proof yet that removing cheap instructions speeds frames: needs an on/off test with two copies of the hot code | scratch scripts `mix.py`, `pat.py`, `side.py` (not in the repository); `FEXCore/Source/Interface/Core/JIT/BranchOps.cpp`, `Arm64Emitter.h` in the vendor tree |

## Game Mode history

So it is in one place:

1. **27 Dec, 14:15. Switched ON.** Two keys in the app's Info.plist tell iOS the app is a game. Row `gamemode`:
   20.7 fps, quiet spot, normal world, rested, one run. Before it, `lod-rested`: 25.2 fps at 14:04, same spot, same
   settings, Game Mode off. So no gain in its one run. Twenty minutes earlier `cool20` had also read 20.1 with
   nothing else changed, so a single run that low can be chance.
2. **27 Dec, 14:22.** Row `gamemode-qos`: 26.8 fps, Game Mode on plus helper threads on the slower cores.
3. The write-up lists "telling iOS the app is a game" under ideas that gave nothing. The keys were left in. Every
   run since 27 Dec 14:15 has had Game Mode on.
4. **30 Dec. Switched OFF for a heat test** with the new `GAME_MODE=0` build switch. Same watts, same heat, same fps as with it on (6.38 against 6.42 W at cap 30). Did nothing either way.

## Known dead ends

- Resting the phone 20 minutes instead of 4: no faster.
- Raising or lowering the priority of helper threads: nothing (32.8 against 32.8 ms over 18 pairs).
- Skipping hidden shapes (0.7 ms at best) or drawing them in simplest form (0.01 ms).
- Thinning leaves.
- Buffer reuse: 0.03 ms.
- Unreal's general "fewer animation updates" switch.
- A 3D picture smaller than 60% (25%, 30%): no faster in the crowd, no less power.
- Simplifying shapes harder (`MESH_PIXELS=8`): fewer corners, same fps.
- Smaller physics search groups (`p.AABBMaxChildrenInLeaf=40`).
- Graphics extras off in the crowd (shadows, shading, fog, decals): inside the noise.
- Lighter settings on the low-power cores: no faster.
- A cap of 30, 20 or 15 fps for heat: steadier, but the phone draws the same 5.6–6.5 W and gets as hot.
- A power governor at 900 mW: no change.
- Any mix of thread priorities for heat: either hot at 30 fps, or cool at 14–19 fps.
- All threads on the low-power cores: cool, but 13–17 fps.
- A faster game clock: saves processor time in the calm world, nothing shown in the crowd.
- Hand-written replacement loops: faster on the Mac, much slower in one phone run, cause unknown.
- Leaner (smaller) translated code: not faster.
- Answering Windows-service requests on the asking thread: nothing proven, and no faster file opens.
- Cloth physics off, bouncy parts off, fancy lighting off: about +1 fps each alone, but they do not add up.
- Xcode's Power Profiler over the cable: records nothing while the phone charges.
- Telling iOS the app is a game (Game Mode on): no gain in its one run. Turning it off for heat (30 Dec): no change in watts or heat.
- Running `pc-build.sh` directly, or the Mac comparison program without the guard.

## Not tried yet

- Whole-function translation, so returns need no lookup (10% of the main thread). `aot/translate.cpp` is an early start. Measured 31 Dec: every safe scheme still checks the return address, so the saving is small.
- An on/off test with two copies of the hot code, to prove whether removing markers, pause checks and dead flag work speeds frames.
- Moving the autosave's file calls off the main thread (one 70–100 ms frame every 30 s).
- Faster folder listings (about 3 ms each).
- The cause of the drops when entering new areas, and of the slow bag.
- Why the hand-written loops ran slower on the phone.
- Measuring power with the phone not charging, by some way other than the battery gauge.
- A speed and heat baseline on the Duo with the current build, written down with the phone named.
- Fights, long sessions and a Bluetooth controller, measured.
- The handoff's untested ideas: lower Pal spawn rate in the world settings, `r.Streaming.PoolSize`, `r.ViewDistanceScale`,
  foliage and grass density as fps tests on the fast cores, Direct3D 12 instead of 11.
