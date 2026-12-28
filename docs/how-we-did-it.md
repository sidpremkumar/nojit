# How we got Palworld running on an iPhone without JIT

*Written 28 December 2026, while the work is still going on. Times are US Eastern.*

> **Check before publishing**
> - **Pocketpair's work.** The name, logo, key art, icon and screenshots belong to Pocketpair. The app is for personal use with your own Steam copy. Never share the app, the recordings or anything in `build/` or `local/`: they contain translated game code.
> - **Licences.** Madeira is GPL-3.0 with extra terms. DXMT is LGPL-2.1 or later, its older parts MIT. FEX is MIT, but Madeira's changes to it are GPL-3.0 or later. Wine is LGPL. Read each licence file before sharing any changed code.
> - **No upstreaming.** FEX does not accept AI-written code. Our changes must not be sent there.
> - **Steam.** The protection in the game file was left alone and ownership is checked by Steam. Keep the wording exact, so nobody reads this as a bypass guide.
> - **Private details.** This text leaves out account names, device ids and save ids. Check your own screenshots for them: the menu shows the Steam name.

## The short version

Palworld is a Windows game for PC processors. An iPhone has neither. Existing tools can run it by translating the code *while you play*, but iOS only allows that with a debugger attached, which on iOS 27 means a VPN app and a pairing ritual.

We moved the translation **ahead of time, onto a Mac**. The iPhone gets ordinary signed code, like any other app.

| | Result | Conditions |
|---|---|---|
| Runs without JIT, VPN or debugger | Yes, from launch into the world | iPhone 16 Pro Max |
| Main menu | 28 → **60 fps** | One fix, 27 December |
| Launch to menu | 77 → **29 s**, later 19 s | Same phone |
| Game world, same quiet spot | 17.6 → **42.7 real fps** | Low, rested phone, normal Pals, one run each |
| Meadow, normal Pals | **41.5 real fps** over 4 minutes | Low; fell to 35 in the last 30 seconds |
| What you see when playing | **30 real + 30 made-up = about 60** | Low; held for 5 minutes on a hot phone |
| High settings | About 21 real fps | One spot |
| Time spent | **95 hours on the calendar, about 31 active** | From the session's timestamps |

What is **not** true yet: 60 *real* frames in the open world, a speed measurement on the iPhone Duo with this version, or downloading the game inside the app.

![Frame rate step by step](img/fps-by-step.png)

## 1. The problem

Four things stand between Palworld's file and an iPhone:

1. **Wrong processor language.** The game is x86-64; the iPhone runs ARM64.
2. **Wrong operating system.** The game calls Windows; the phone runs iOS.
3. **Wrong graphics language.** The game speaks Direct3D; the phone speaks Metal.
4. **iOS refuses new code.** An app may only run code that was signed before it was installed.

[Madeira](https://github.com/willfaust/Madeira) already solves the first three with Wine, FEX and DXMT. For the fourth it uses **JIT**: translate a piece, write it to memory, run it. iOS permits this only for a program being debugged. Madeira's in-app method connects to the phone's own debugger through LocalDevVPN, a VPN from the phone to itself.

**How well did the JIT route work?** After a day of setup and memory tuning on the Duo, the world went from about 1 fps to about 20 fps while walking. It ran at 55–60 fps for the first few seconds, before iOS cut the processor's power. That showed two things: the phone had the strength, and power was going to be the real limit.

## 2. How it works

```mermaid
flowchart TD
    subgraph MAC["On the Mac, before playing"]
        G["Palworld's own Windows files, unchanged"] --> F["FEX translates PC code to ARM code"]
        R["Recordings of code the phone still missed"] --> F
        F --> L["Join the pieces, fix known slow spots"]
        L --> S["Sign as normal app libraries"]
    end
    subgraph PHONE["On the iPhone, while playing"]
        S --> C["Signed game code"]
        W["Wine: Windows, as ARM code"] <--> C
        T["Steam's own client: sign-in, ownership"] <--> C
        C --> D["Direct3D 11 calls"]
        D --> X["DXMT turns them into Metal"]
        X --> Q["Our graphics savings"]
        Q --> I["Made-up frame between two real ones"]
        I --> P["Picture on screen"]
        C -. "code nobody translated yet" .-> N["Stop and record it"]
    end
    N -.-> R
```

### Translating ahead of time

**In plain words.** Think of a book. JIT is an interpreter whispering each sentence as you read. We have the book translated beforehand and print it. The hard part is that a program is not read front to back: it jumps around, and some jump targets are only computed while running. Miss one page and the reader falls through the floor.

**Underneath.** FEX works in *blocks*: short runs of instructions that end in a jump. For each block we store its original address, its entry points and the ARM code. A library holds the code and an index sorted by address.

Finding the blocks took several methods, because each misses something:

- **The game's own function tables.** Windows programs list their functions for error handling. This gave 421,783 starting points in the first check, and 487,746 when the phone translated the whole set.
- **Jump tables read from the files.** A `switch` jumps through a table. One sweep found **10,859** missing places. Found one per 4-minute round, that would have been about a month.
- **Every instruction of the memory-copy routines**, since these jump into their own middle.
- **Recording.** Run the game; when it reaches something unknown, note it, stop, and build it into the next version.
- **Loading every library once.** One such pass recorded 229,000 pieces, about as much as 350 ordinary rounds.

**Why it can be trusted.** We ran original and translated code side by side on the Mac with random inputs. 99.92% of 78,638 runs matched. Of the 64 that differed, 24 were divide-by-zero cases, a real gap that was then fixed. This covered 20,000 functions and random input, so it is strong evidence, not proof. One rounding difference is still open.

### Signed code cannot be patched, and that caused most of the trouble

A JIT constantly edits its own output. Signed code is read-only, so each of those edits needed a new answer:

| What FEX does with JIT | What we do instead |
|---|---|
| On first use, rewrites a jump to go straight to its target | `aot/link.cpp` joins the pieces **before signing** |
| Rewrites a memory access that hits an uneven address | `aot/record.py` rewrites known spots **at build time** |
| Changes a stored byte's instruction on the fly | Performs the store by hand |
| Bakes in addresses that change with each launch | Every library gets a **fixed address** |
| Generates helper code at startup | That helper code is recorded and signed too |

### Wine: Windows without Windows

Wine supplies the Windows functions the game calls. The ARM64EC form is built as ARM code that can call PC code and be called by it, so Windows' side needs no translation. Only the game's side does. Wine's server, normally a separate program, runs inside the app, because iOS apps cannot start other programs.

### Steam's protection stays as it is

The game's start address lies in a wrapper made by Steam. It checks ownership and unpacks the real code. We translated **the wrapper's own code** and let it run normally. Valve's client runs inside the app, you sign in, Steam confirms you own the game, and the wrapper does its work. Nothing was removed, patched or faked.

### Graphics: from Direct3D to Metal

DXMT receives the game's Direct3D 11 calls and issues Metal ones. It has a Windows half and an iPhone half. The iPhone half became our best place for savings: it sees everything the game draws, and we can change it without touching the game.

### Made-up frames

The game draws 30 real frames a second. Between each pair, Apple's MetalFX builds one from the picture, depth and motion of its neighbours. You see about 60. **The controls still respond like 30**, perhaps slightly slower, because the real frame has to wait its turn.

### Test worlds and the test robot

Nobody can hand-test 137 runs. `aot/ios/bench.sh` opens the game, presses the buttons, loads the same world, walks the same path, measures for a set time, photographs the screen, closes the game and waits for the phone to cool. We also learned to read and write saves of a **throwaway test world**, which gave us worlds with 3, 6 and 20 times the wild Pals and a base of 1,991 pieces.

## 3. Timeline

![Time per phase](img/time-by-phase.png)

"Active" adds up the gaps of 10 minutes or less between events in the work session. It includes tests being watched. Longer gaps can be sleep, a phone that was away, a big copy, or tests running by themselves; the timestamps cannot tell these apart. Allowing only 5-minute gaps gives 22 hours; allowing 15 gives 37.

| # | Phase | Started | Calendar | Active | What happened |
|---|---|---|---|---|---|
| 1 | Madeira with JIT | 24 Dec 09:41 | 30.4 h | 3.4 h | Sign-in and signing trouble, a 40 GB copy, then 1 → 20 fps on the Duo |
| 2 | Proof | 25 Dec 16:03 | 1.6 h | 1.3 h | Translated game functions run signed on the Duo; the Mac crashed once |
| 3 | Windows and graphics | 25 Dec 17:38 | 5.9 h | 2.2 h | First Windows program 18:06, first triangle 18:33, first PC program 19:11 |
| 4 | Steam and first starts | 25 Dec 23:34 | 9.4 h | 4.3 h | Game code first runs at 02:38 on the 26th; Steam sign-in works at 06:39 |
| 5 | Simulator | 26 Dec 08:57 | 3.8 h | 2.3 h | First game frame 09:21; 30,000 frames, though on a nearly empty screen |
| 6 | Black screen to title | 26 Dec 12:44 | 20.3 h | 5.9 h | A second phone, two hidden crashes, slow copies |
| 7 | Title to world | 27 Dec 09:02 | 1.6 h | 1.6 h | Title 09:02, menu 09:03, **in the world 09:15**, walking outdoors 10:39 |
| 8 | Graphics speed-ups | 27 Dec 10:39 | 9.6 h | 5.2 h | 17.6 → 42.7 fps in the quiet spot |
| 9 | Crowds, bases, smooth 60 | 27 Dec 20:17 | 10.5 h | 3.4 h | Mostly unattended tests overnight; made-up frames solved at 05:46 |
| 10 | Playing, leaner code, menu | 28 Dec 06:45 | 2.1 h | 1.5 h | First hands-on play; menu, controls and overlay; ongoing |

The most striking part is phases 6 and 7. The title screen took 20 hours to reach; the world followed **13 minutes** later. By then the missing code had been collected in the simulator.

## 4. The improvements

Unless noted: iPhone 16 Pro Max, Low settings, real frames. "Rested" means the phone cooled before the run.

### Making it start and load

| Change | Why it works | Before → after | Measured |
|---|---|---|---|
| **Rewrite uneven memory accesses at build time** | Each one was a detour through the operating system | First frame 42 → **9 s**; detours in a test run 6.5 million → 10 | Simulator, 26 Dec |
| **Join jumps before signing** | Every jump had queued at one lock, on all cores | Menu 28 → **60 fps**; start 77 → **29 s**; world on High 1.6 → about 9 fps, partly other changes | Phone, 27 Dec |
| **Use Madeira's own switches** (fast thread sync, disk-backed memory, half-size textures) | Its app sets them, not Wine, so we had lost them | Memory over 6 GB → **4.8 GB** in the world | Phone |

The first is a good example of the whole project. PC processors tolerate a number stored at an uneven address. The ARM instructions used to imitate the PC's strict memory order do not, and raise an exception. JIT repairs the instruction once. We could not, so every visit paid the full price. The fix swaps in a plain access plus a memory barrier.

### Making the graphics lighter

Our first guess was that translated code was slow. Measuring said otherwise: the **graphics chip was 99% busy**, needing 69 ms for a frame, while the main game thread worked about a third of the time.

| Change | What and why | Effect |
|---|---|---|
| **Lighter ground** | Distant ground was drawn at close-up detail. Corners in the main step fell from 19 to 8.5 million | Graphics time about 81 → 59 ms with the timing tool on |
| **Smaller picture, lighter smoothing** | 960 × 540, stretched; Unreal's heavy TSR replaced by TAA | 17.6 → 21.8 fps, rested |
| **Simpler shapes** | Our layer makes simpler copies of heavy objects as you play | 21.8 → 24.4 fps, rested |
| **Detail by size on screen** | A small object gets a simpler copy. 281 → 109 million points a second | 24.4 → 25.2 fps: the processor was now the limit |
| **Graphics memory from a pool** | The game asked iOS for memory thousands of times a second. About 99% of requests now stay inside the app | 26.8 → **32.0 fps**, rested |
| **3D world at 60% size** | The world is drawn smaller; text and menus stay sharp | 32–35 → **43 fps** in the quiet spot; saves 5–6 ms of graphics time |
| **Lighter effects** | Softer shading, reflections, glow and light rays turned down | 36.9 → **41.3 fps**, switched 12 times in one run |
| **Better triangle order** | Same triangles, sorted so the chip reuses its work | About 18% less time per corner in the main step; overall gain unclear |

![On/off tests](img/on-off-tests.png)

The chart is the most trustworthy evidence here. Turning one change on and off inside a single run cancels out heat and scenery.

### Doing less processor work

![Work per frame](img/work-per-frame.png)

Frames per second swing with heat. **Work per frame** hardly does, so we began to count instructions, processor time and energy. In the same quiet spot, instructions fell 43%, processor time 35% and energy 48% between the first and last build shown.

- **Memory blocks reused, helpers on slower cores.** Rested, no gain: 32.0 and 31.4 fps. On a hot phone, 15.8 → **22.2 fps**.
- **Tracking notes only when needed.** With 20 times the Pals, one copy function used 88% of the time of the thread that feeds the graphics chip. After the fix it used about 2%. The best speed there stayed around 8 fps, but the worst collapses, down to 2.8, were gone.
- **243 more uneven spots.** After the first real play session, the log showed about 560 interruptions a frame during a slow minute at 17–26 fps. Chopping a tree with the new version stayed around 30 fps with 1 interruption a frame. The old version was not re-tested on the tree, so the cause is very likely, not proven.

- **Leaner code, second pass (28 December).** A recording showed where the bookkeeping sat: a "may I be paused?" check at every place a call returns, and a marker before every call that nothing read. Removing both cut the pause checks from 6.5 to 2.2 million. In the crowd world: **29.8 fps and 126 ms of processor time per frame**, against 29.1 fps and 132 ms. That gap is inside the noise: two identical runs can differ by up to 15%, so this counts as "no worse", not as a gain.
- **What the recording taught us.** The main game thread is the limit in a crowd: it uses about 90% of one core, and only three quarters of that on the fast cores. Cutting instructions barely cut time (20% fewer instructions, 1% less time in the calm world), so the remaining cost is waiting on memory, not bookkeeping. In the crowd the graphics chip is busy only about half the time (17 ms in a 34 ms frame), so there the processor is the limit; in quiet scenes it is the other way round.

### Looking like 60

The game kept locking to exactly **20 fps** with made-up frames on, even in menus where the graphics chip was mostly idle. That detail ruled out "too slow". The cause was the screen's three picture buffers: one game frame held two of them, which forced a wait of three screen refreshes, or 50 ms.

Now each frame holds one, and a small helper presents the second picture 1/60 of a second later. Result: 29.9 real frames plus as many made-up ones. In the longest test the counter showed 12,000 made for 12,000 frames, none late.

A clean-up step copies still text from the real frame and falls back to the real picture where the guess is bad. In the first hands-on session the picture passed: no shimmer noticed on the character.

### Fixing wrong pictures

On High, distant trees and mountains were black. A distance-shadow effect was not working in our version. It is now switched off, and the one spot checked looks right.

## 5. All the measurements

![All speed tests](img/fps-all-runs.png)

Similar builds in similar places range over 5 fps or more. Heat, scenery and wandering Pals all move the number. A single run proves little, which is why the on/off tests exist.

![Pals and speed](img/pals-and-speed.png)

With normal Pals, the graphics chip is the limit. With 6 times as many, it is the processor. At 20 times the graphics chip was only 17% busy. The game's own maximum is 3 times.

| Scene | Real fps | Notes |
|---|---|---|
| Base of 770 pieces | 52.3 | Walls hide the scenery, so easier than a field |
| Base of 1,991 pieces, street | 43.8 | Normal Pals |
| Same, 6 times the Pals | 31.9 | |
| Bag open | 22–26 | Made-up frames on, hot phone |
| All drawing switched off | 55–60 | Hot phone; shows the translated game can nearly keep up |

## 6. What failed, and what it taught us

**The leaner translation was not faster in its first crowd test.** We removed needless jumps and padding and used shorter memory instructions. The busiest code became 22% smaller.

![Leaner code](img/leaner-code.png)

It ran at **28.3 fps against 31.1**, using slightly fewer instructions but more time and energy. In the calm world, where frames are capped, it held 29.9 fps and used fewer instructions (243 against 302 million) with nearly the same processor time. These are single runs and 25 pieces of code were still missing, so the question is open. Smaller code is not automatically faster code.

**The hand-written loops made one run much slower, and we don't know why.** They were 1.6 to 2.8 times faster on the Mac and gave the same answer in 1.2 million checks. Yet that build ran the crowd at **21.6 fps against 31.1**, with 64% more instructions a frame. The amount of drawing also differed, so part of it may be the scene.

**We crashed the Mac.** On 25 December the comparison program grew to about 9 GB of memory records until macOS panicked. Every such run now goes through a guard with time and memory limits.

**We overheated the phone.** Tests ran back to back for about an hour while iOS rated the phone "very hot". The warning was in the logs, unread. Tests now wait for "cool" and close the game afterwards. Heat matters: iOS cuts the fast cores from about 3.9 to 1.3 GHz.

**A record that was partly wrong.** One version hit 33.3 fps, but its shortcut drew a brown slope over a river. The corrected ground first cost speed; a second design got most of it back.

**Hours lost to a wrong build command.** One script was run directly instead of through its wrapper. That left out about 80 libraries, and two hours went into copying files by hand to treat the symptom.

**Ideas that gave nothing:**

| Idea | Result |
|---|---|
| Resting the phone 20 minutes instead of 4 | 20.1 fps, slower than the 24.4 before it |
| Telling iOS the app is a game | 20.7 fps in its one run |
| Raising the priority of the busiest threads | About 0.5%, could be chance |
| Skipping hidden shapes | At best 0.7 ms a frame |
| Drawing hidden shapes in simplest form | 0.01 ms |
| Thinning leaves | Only 9 of 235 heavy shapes were loose pieces |
| Capping at 30 fps to stay cool | Steadier, but heated just as fast |
| Fewer animation updates for Pals (Unreal's general switch) | No gain; the game's own switch did work, see below |

**Making the game's clock faster made the game slower.** The busiest single function was Unreal's "wait a few cycles" loop in its helper threads. The phone's cycle counter ticks at 24 MHz where a PC's ticks at a few GHz, so those helpers spin about a hundred times longer than intended. We made the counter look 64 times faster. In the capped calm world that saved 15% of processor time (69 against 81 ms a frame). In the crowd a single run read lower (27.2 fps against 29.8), but identical runs later turned out to differ by that much on their own, so the crowd result is unproven either way. We kept the slow clock because nothing showed a gain where it matters.

**A page of start-up code has to match the translator exactly.** The translator writes a small piece of code when it starts, and we sign a copy of it into the app. After a one-line change to the translator the app died at launch: the piece no longer matched its signed copy, and iOS will not run unsigned code. The fix was to record the piece again. The lesson: every byte that runs must come from the same build.

**Thread priorities mostly did nothing, with one exception.** Raising or lowering the helper threads' priority changed nothing measurable in the crowd (32.8 against 32.8 ms a frame over 18 paired stretches). The exception is the main game thread: marked as time-critical it stayed on the fast cores all of the time instead of three quarters (recorded). It is now the default. Its effect on fps is a few percent at most.

**The graphics chip was not the limit in the crowd.** Our own "graphics busy" number followed the frame time whatever we did to the graphics settings. A Metal recording settled it: in the crowd the chip was **idle 61% of the time**. The limit there is the main game thread.

**Identical runs differ by up to 15%.** Two runs with the same settings gave 32.8 and 38.3 ms a frame. Since then only tests that switch a setting on and off inside one run count.

**The game has its own hidden speed switches.** Scanning the game file for setting names found Palworld's own (`pal.…`). Most were already on. One helped: working out Pals' animation every 3rd or 4th frame instead of every frame gave **+1.9 to +3.1 fps in the crowd with about 45 million fewer instructions a frame** (on/off inside one run; rates 2, 6 and 8 showed little). It is in the menu as "Pal animation" (off by default). Cloth physics off and bouncy-part physics off each showed about +1 fps alone. **Stacked together, over 7 on/off pairs, all of them gave only +0.6 to +1.1 fps, and +1.7 with the fancy lighting off as well.** The single results did not add up; each was partly noise. Turning off the fancy lighting and reflections gave +1.5 fps in one test and +0.7 in another; not a default.

## 7. Making it an app

- **Menu.** Opening the app shows Palworld's official art and logo, then guides you through Steam sign-in, settings and Play. It has been seen working on the phone.
- **Settings.** Low, Medium and High, plus single choices such as resolution scale, shadows, view distance and frame generation.
- **Steam Cloud.** The app compares cloud and phone and never copies until you start the first sync. Replaced saves are backed up. The check works: 165 files found. **Copying itself has not been tested.**
- **Controls.** An Xbox layout drawn over the game. Touches are sent through Windows' own controller system, so the game sees an Xbox controller. The signals were checked in the simulator; playing with them on the phone is still being tested.
- **Bluetooth controllers.** The on-screen controls hide when one connects. Hiding was seen in the simulator; no real controller has been tried.
- **Performance overlay.** Off, FPS or Full: slowest frame, processor, memory, heat and battery. With frame generation on, its FPS counts made-up frames too.

## 8. Still open

- 60 real frames in the open world. A frame would need to fit in 16.7 ms; graphics alone took about 22–26 ms in a normal scene.
- The Duo's speed with this version.
- What slowed the hand-written-loop run (likely the same helper-thread waiting effect as the faster clock).
- Short drops when entering new areas, and the slow bag.
- Fights, long sessions and sound have not been properly tested.
- Code nobody has reached yet can still stop the game once.
- Online play shows a network error at the start. Single player is unaffected.
- Downloading Palworld inside the app.
- A game update means translating and installing again.

## 9. Words used here

| Word | Meaning |
|---|---|
| **AOT** | Ahead of time: translate before running |
| **JIT** | Just in time: translate while running |
| **Signed code** | Code approved before installing, and read-only afterwards |
| **x86-64 / ARM64** | The languages of PC and iPhone processors |
| **Wine** | Provides Windows' functions on other systems |
| **ARM64EC** | ARM code that can mix with PC code in one program |
| **FEX** | Translates PC processor code to ARM |
| **DXMT** | Translates Direct3D to Metal |
| **Madeira** | The iOS project that combines these, and our starting point |
| **Block** | A short run of instructions ending in a jump |
| **Unaligned access** | Reading memory at an address that is not a neat multiple |
| **Memory order** | The promise about when one core sees another's writes; PCs promise more than ARM |
| **Frame generation** | Building a picture between two real ones |
| **ms per frame** | Time to make one picture: 33 ms is 30 fps, 16.7 ms is 60 |

## 10. Angles for a blog post

1. **"An iPhone won't run new code. So we translated the game first."** The main story.
2. **The jump that cost half the frame rate.** One lock, 28 → 60 fps in the menu.
3. **Exactly 20.** How a suspiciously round number gave away the bug in the made-up frames.
4. **We blamed the wrong chip.** Measuring before rewriting.
5. **A benchmark that lies.** Heat, wandering Pals and why on/off tests beat before/after.
6. **33 fps, with the wrong ground.** Check the picture as well as the number.
7. **One person, one AI, four days.** The session has 137 recorded speed tests and more than 2,700 shell commands, along with the mistakes above.

## Where the numbers come from

Frame rates: [`bench.tsv`](bench.tsv). Work per frame and on/off tests: result files of each run in `build/pg-dl` (not shared). Dates and durations: timestamps of the work session. Graphs: [`make_graphs.py`](make_graphs.py). The older [`report.html`](report.html) describes 26 December only.
