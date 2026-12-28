# Adding a game

This is the method that got the first game (Palworld) running, mapped to the scripts in
this repository. Read [how-we-did-it.md](how-we-did-it.md) first for the story and the
numbers.

**Rough edges, said up front.**

- A game's names, paths, Steam app id and default settings live in one folder,
  `games/<id>/`, and the scripts take `GAME=<id>`. Some things are still written for the
  first game in shared code: the graphics choices in the menu, the touch controls, the save
  tools. The list is in [What is still Palworld-specific](#what-is-still-palworld-specific).
- Without `GAME`, every script builds and tests Palworld.
- Some test scripts call helpers that live in the untracked `build/` folder. See
  [Helpers that are not in the repository](#helpers-that-are-not-in-the-repository).
- Only games on Direct3D 11, started through Steam, have been tried.

**Rules.** No game files, translated code or game art in the repository. Leave copy
protection as it is. Personal use with your own copy. Full list:
[CONTRIBUTING.md](../CONTRIBUTING.md).

## 1. What you need

- An Apple silicon Mac with Xcode.
- An iPhone, plugged in and unlocked, with Developer Mode on. The first game was measured
  on an iPhone 16 Pro Max.
- Signing: an App ID whose profile grants Apple's two memory permissions (increased memory
  limit, extended virtual addressing). Without them the largest translated library cannot
  be loaded. `scripts/provision.sh` asks Xcode for such a profile. The README does not say
  whether a free Apple account can get these permissions; check that first if you have no
  paid account. The simulator does not need them, which also means it hides the problem.
- Your own copy of the game on Steam.
- The Madeira source in `vendor/madeira-src`, with its toolchains and built libraries, and
  `local.env` (copy `local.env.example`). See "Build and run" in the [README](../README.md),
  including the FreeType step.
- `ios-deploy` and Python 3 with Pillow (the test scripts use both).

## 2. Give the game its folder

```bash
cp -r games/_template games/<id>
```

`<id>` is a short lower-case name. Fill in `games/<id>/game.env`: every key is explained in
the file, and [games/palworld/game.env](../games/palworld/game.env) is a filled-in one. You
need the game's name, its Steam app id, its folder under `steamapps/common` and the path of
its program in that folder. The rest can stay empty until you know it. Nothing else has to be
edited to build: `aot/game.sh.inc` reads the file for every script, and the build writes the
values into the app (its name, and two small generated files for `aot/ios/gfx_app.mm` and
the menu).

From here on, put `GAME=<id>` in front of every command. The other settings the scripts
already took (`APP_ID`, `PHONE`, `SIM`, `BUILD_ONLY`, `RECORD_MB`, `WATCH`, `LIMIT`, `QUIET`)
work as before. A new game builds into `build/<id>/phone` (`build/<id>/sim` with `SIM=1`),
so two games' recordings never mix.

## 3. Baseline: run it in Madeira with JIT first

Do this before any ahead-of-time work. It tells you whether Wine and DXMT can run the game
at all, and it puts the game's files where the tools expect them.

- `scripts/fetch.sh`, `scripts/provision.sh`, `scripts/resign.sh`, `scripts/verify.sh` and
  `scripts/install.sh` install the stock Madeira release, signed for your phone.
  [handoff.md](handoff.md) has the manual steps and what to record.
- Sign in to Steam in Madeira, install the game, start a new single-player world at the
  lowest settings.
- Write down: how far it gets (window, menu, world), fps in the first minute and later,
  memory, heat, and Madeira's log (`scripts/pull-logs.sh`).

If the game does not reach its menu with JIT, fix that first or pick another game. The
ahead-of-time route removes JIT; it does not make an unsupported game work.

The game's files must end up in `local/madeira-data/Documents/wine/drive_c/...` on the Mac
(that is where `aot/ios/game.sh` looks for the program named in `game.env`). `local/` is
gitignored and must stay that way.

## 4. Collect the code to translate

A program is not read front to back, so no single method finds all its code. These are the
methods used, with what each found for the first game:

| Method | Tool | Found for Palworld |
|---|---|---|
| The program's own function tables | `aot/starts.py`, `build/aot/coverage` (built by `aot/build.sh` from `aot/coverage.cpp`) | 421,783 starting points in the first check; 487,746 when the phone translated the whole set |
| Starting points of the game's own x64 libraries | `aot/x64starts.sh` | Not counted separately |
| Jump tables read from the files | `aot/tables.py` | 10,859 missing places in one sweep. One per 4-minute round would have taken about a month |
| Every instruction of the memory-copy routines | `aot/inside.py` | Needed because these jump into their own middle |
| Places recorded code jumps to that are not recorded | `aot/missing.py` (run by `aot/ios/pc-build.sh`) | Not counted separately |
| Recording: run, stop at unknown code, note it | `aot/record.py`, `aot/ios/x64-record.sh` | Every round adds what that run reached |
| Loading every library once | The file `aot-harvest` in the app's `Documents/prefix/drive_c` | One pass recorded 229,000 pieces, about as much as 350 ordinary rounds |

Every x64 library of the game needs a fixed address so its translated code can be signed.
`aot/x64slots.py` hands those out and stores them in `games/<id>/x64slots.json`. A new game
has no table; `x64slots.py` makes it on the first build (`pc-build.sh` runs it when `X64DIR`
is set, as `game.sh` does). Slots never change once given, so keep the table and commit it.

The first build of a new game has no starting points on file yet. It finds the program's own
by itself (slowly), and takes the libraries' once you have run
`GAME=<id> bash aot/x64starts.sh "<the Steam folder in local/>" build/<id>/x64starts.bin`.

Skip what you do not need. Palworld's built-in browser (`libcef.dll`) holds more code than
the game; its `game.env` starts the game with `GAME_ARGS="-nocef"` instead of translating it.
`SLOTS_SKIP` in `game.env` names libraries that get no slot.

## 5. Translate, join, sign

One script does all of it. **Always build through `aot/ios/game.sh`.** Running
`aot/ios/pc-build.sh` directly builds for the test scene, leaves out about 80 libraries and
drops recordings.

```bash
GAME=<id> BUILD_ONLY=1 bash aot/ios/game.sh
```

What happens inside:

- `aot/game.sh.inc` reads `games/<id>/game.env`.

- `aot/steam/build.sh` builds the in-process Steam host.
- `aot/closure.py` finds the Windows libraries the program loads.
- `aot/prune.py` drops recordings for libraries that were rebuilt or moved.
- `aot/record.py --library` turns each recording (`rec/*.rec`) into a library, and rewrites
  known uneven memory accesses (`unaligned.json`) at build time.
- `aot/link.cpp` joins jumps between translated pieces before signing. This one step took
  the first game's menu from 28 to 60 fps.
- The result is signed into `build/<id>/phone/PcApp.app` (`build/<id>/sim/PcApp.app` with
  `SIM=1`). Palworld keeps its older folders, `build/pg` and `build/sim`.

`aot/merge.py` puts a newer translation of part of a program together with an older one
that covers more. No script calls it; read its header for the arguments.

`aot/translate.cpp` is the earlier whole-program translator from the proof stage (see
`aot/build.sh`, `aot/build-run.sh`, `aot/test.sh`). The phone build uses recordings instead.

Hand-tuned replacements for a game's busiest loops are possible but are not included in
this repository. `aot/record.py` picks up an
`aot/faster.py` if you write one, and works without it.

## 6. Run, and loop until nothing is missing

A run that reaches code with no signed translation stops with exit code 2567 and records
it. The next build includes it.

Simulator first. For the first game, the code missing between the title screen and the
world was collected there, and the phone then went from title to world in 13 minutes:

```bash
GAME=<id> SIM=1 QUIET=90 RECORD_MB=600 LIMIT=3600 WATCH=900 bash aot/ios/game.sh 25
```

Then the phone:

```bash
GAME=<id> QUIET=40 RECORD_MB=600 LIMIT=1500 WATCH=300 bash aot/ios/game.sh 20
```

`WATCH` is how long one run may take, `LIMIT` how long the whole loop may take. The number
is the count of rounds. `aot/ios/x64-record.sh` is the loop; its exit codes are in its header.

A black screen with a `[win-text]` line in the log usually names a Windows library the game
loads by name. Add it to `EXTRA_DLLS` in `game.env` and build again.

Once the game reaches a world, `aot/ios/world-loop.sh name Low` plays the test world,
collects what was missing, rebuilds and installs, until a whole run finishes. It needs the
test robot set up for your game first: see
[Helpers that are not in the repository](#helpers-that-are-not-in-the-repository).

After the first real play sessions, run `aot/ua.py build/<id>/phone <logs>` to find memory accesses
the phone took the slow way, so the next build rewrites them. `aot/ios/carry.py` carries
known ones over to a new translation.

Read the README's "Things that cost time" before you start. Most of those will happen
again with a new game: missing Windows libraries that look like a black screen, an
invisible error box, a flooded log, libraries landing on addresses Windows needs.

## 7. Measure

Follow `.claude/skills/measure-performance/SKILL.md`, or in short:

- Wait for a cool phone. `aot/ios/bench.sh` does this and closes the game afterwards.
- `aot/ios/bench.sh name Low` runs one repeatable test and adds a line to `docs/bench.tsv`.
- `aot/ios/perframe.py log` gives work per frame, which hardly changes with heat.
- `aot/ios/ab.py log` reads on/off tests made inside one run.
- Identical runs can differ by up to 15%. Quote fps with device, settings and heat state.

## 8. Optimise

Follow `.claude/skills/optimize-a-game/SKILL.md`. Find out first whether the graphics chip
or the main game thread is the limit. Then write what you measured into `games/<id>/README.md`
and into that skill. Settings that proved themselves go into `game.env` (`DEFAULT_CVARS`,
`SCREEN_W`, `SCREEN_H`, `THREAD_QOS`), so the next build starts with them.

## What is still Palworld-specific

What a game needs is in its folder, and these read it: `aot/ios/game.sh`,
`aot/ios/pc-build.sh`, `aot/ios/gfx_app.mm` (through a generated header), the menu's Swift
files (through a generated `GameConfig`), `aot/menu/art.sh`, `aot/menu/try.sh`,
`aot/x64slots.py`, `aot/x64starts.sh`, `aot/inside.py`, `aot/tables.py`, and the test
scripts `aot/ios/play.sh`, `look.sh`, `bench.sh` and `world-loop.sh`.

These are still written for the first game. Change or replace them for yours:

| What | Where | Why it is not in `game.env` |
|---|---|---|
| The menu's graphics choices: which settings exist, the lines written to `GameUserSettings.ini` and `Engine.ini`, the game's own section (`/Script/Pal.PalGameLocalSettings`) and `pal.*` switches | `aot/menu/GameSettings.swift`, the settings rows in `aot/menu/Menu.swift` | It is code, not values. Only the folder and the picture size come from `game.env` |
| Touch controls: which key each on-screen button presses | `aot/menu/Controls.swift`, `aot/ios/pad.h` | The buttons follow one game's keys |
| Steam Cloud | `aot/menu/CloudSaves.swift` | Works from the app id and folders in `game.env`; only tried with one game |
| Save tools (Palworld's save format and world rules) | `aot/save/` | One game's file format |
| Test robot: world files named `Level.sav` and `WorldOption.sav`, settings files of an Unreal Engine game, the "how black is the arch" check | `aot/ios/bench.sh`, `aot/ios/look.sh` | Tied to one test world. The world's name, the tap points and the screen detection are in `test.env` and `screen.py` |
| Discord handling | `patches/wine-discord-offline.patch`, switched on with `REFUSE_DISCORD=1` | A patch to Wine |
| Names in code: the class `PalMenu`, the functions `pal_pictures` and `pal_longest_wait`, the test switch `PAL_PLAY` | `aot/menu/`, `aot/ios/gfx_app.mm` | Only names. They do nothing game-specific |
| The store and the engine | everywhere | Only Steam games are started and signed in. The default settings and the test scripts assume Unreal Engine |

Should carry over unchanged: `aot/record.py`, `aot/link.cpp`, `aot/starts.py`,
`aot/missing.py`, `aot/inside.py`, `aot/tables.py`, `aot/prune.py`, `aot/wine/signed.c`,
the app shell and record loop in `aot/ios/`, and the patches in `patches/`.

## Helpers that are not in the repository

`aot/ios/look.sh`, `aot/ios/bench.sh` and `aot/ios/world-loop.sh` call
`build/pg-dl/go.sh` (install, start, load the first world) and `build/pg-dl/follow.sh`
(fetch a picture and the log), and read starting config files from `build/pg-dl/cfg`
and saves from `build/save/`. `build/` is not tracked, so a fresh clone does not have
these. You need to write your own for your game and phone: `aot/ios/play.sh` and
`aot/ios/tap.sh` show how to start the game, tap and take a picture. `play.sh` works for any
game once `games/<id>/screen.py` names its screens and `games/<id>/test.env` says where to
tap on each (`TAP_<screen>="x y"`) and where to stop (`PLAY_GOAL`).

The on/off test switch (`MADEIRA_AB`) and the `[ab-pair]` log lines are written by the
graphics layer in `vendor/madeira-src/dxmt`, which is fetched, not tracked. Check that
your DXMT checkout has it before relying on `aot/ios/ab.py`. The changes are in `patches/current/dxmt.patch`.

## When you are done, or stuck

Fill in `games/<id>/README.md` (the template has the shape), add a row in
`games/README.md`, and open a pull request with the whole `games/<id>/` folder. See
[CONTRIBUTING.md](../CONTRIBUTING.md).
