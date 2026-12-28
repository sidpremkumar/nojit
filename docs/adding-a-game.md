# Adding a game

This is the method that got the first game (Palworld) running, mapped to the scripts in
this repository. Read [how-we-did-it.md](how-we-did-it.md) first for the story and the
numbers.

**Rough edges, said up front.**

- There is no single per-game config file yet. Game names, paths and the Steam app id are
  written into several scripts and source files. The list is in
  [What is Palworld-specific](#what-is-palworld-specific).
- The README and several scripts assume Palworld.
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

## 2. Baseline: run it in Madeira with JIT first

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
(that is where `aot/ios/game.sh` looks for the program). `local/` is gitignored and must
stay that way.

## 3. Collect the code to translate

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
`aot/x64slots.py` hands those out and stores them in `aot/x64slots.json`. The stored table
is Palworld's. For a new game, start from an empty table and let `x64slots.py` fill it
(`pc-build.sh` runs it when `X64DIR` is set, as `game.sh` does). Slots never change once
given, so keep the new table.

Skip what you do not need. Palworld's built-in browser (`libcef.dll`) holds more code than
the game; the app starts the game with `-nocef` instead of translating it. `x64slots.py`
has a `SKIP` list for such libraries.

## 4. Translate, join, sign

One script does all of it. **Always build through `aot/ios/game.sh`.** Running
`aot/ios/pc-build.sh` directly builds for the test scene, leaves out about 80 libraries and
drops recordings.

```bash
BUILD_ONLY=1 bash aot/ios/game.sh
```

What happens inside:

- `aot/steam/build.sh` builds the in-process Steam host.
- `aot/closure.py` finds the Windows libraries the program loads.
- `aot/prune.py` drops recordings for libraries that were rebuilt or moved.
- `aot/record.py --library` turns each recording (`rec/*.rec`) into a library, and rewrites
  known uneven memory accesses (`unaligned.json`) at build time.
- `aot/link.cpp` joins jumps between translated pieces before signing. This one step took
  the first game's menu from 28 to 60 fps.
- The result is signed into `build/pg/PcApp.app` (`build/sim/PcApp.app` with `SIM=1`).

`aot/merge.py` puts a newer translation of part of a program together with an older one
that covers more. No script calls it; read its header for the arguments.

`aot/translate.cpp` is the earlier whole-program translator from the proof stage (see
`aot/build.sh`, `aot/build-run.sh`, `aot/test.sh`). The phone build uses recordings instead.

Hand-tuned replacements for a game's busiest loops are possible but are not included in
this repository. `aot/record.py` picks up an
`aot/faster.py` if you write one, and works without it.

## 5. Run, and loop until nothing is missing

A run that reaches code with no signed translation stops with exit code 2567 and records
it. The next build includes it.

Simulator first. For the first game, the code missing between the title screen and the
world was collected there, and the phone then went from title to world in 13 minutes:

```bash
SIM=1 QUIET=90 RECORD_MB=600 LIMIT=3600 WATCH=900 bash aot/ios/game.sh 25
```

Then the phone:

```bash
QUIET=40 RECORD_MB=600 LIMIT=1500 WATCH=300 bash aot/ios/game.sh 20
```

`WATCH` is how long one run may take, `LIMIT` how long the whole loop may take. The number
is the count of rounds. `aot/ios/x64-record.sh` is the loop; its exit codes are in its header.

Once the game reaches a world, `aot/ios/world-loop.sh name Low` plays the test world,
collects what was missing, rebuilds and installs, until a whole run finishes.

After the first real play sessions, run `aot/ua.py build/pg <logs>` to find memory accesses
the phone took the slow way, so the next build rewrites them. `aot/ios/carry.py` carries
known ones over to a new translation.

Read the README's "Things that cost time" before you start. Most of those will happen
again with a new game: missing Windows libraries that look like a black screen, an
invisible error box, a flooded log, libraries landing on addresses Windows needs.

## 6. Measure

Follow `.claude/skills/measure-performance/SKILL.md`, or in short:

- Wait for a cool phone. `aot/ios/bench.sh` does this and closes the game afterwards.
- `aot/ios/bench.sh name Low` runs one repeatable test and adds a line to `docs/bench.tsv`.
- `aot/ios/perframe.py log` gives work per frame, which hardly changes with heat.
- `aot/ios/ab.py log` reads on/off tests made inside one run.
- Identical runs can differ by up to 15%. Quote fps with device, settings and heat state.

## 7. Optimise

Follow `.claude/skills/optimize-a-game/SKILL.md`. Find out first whether the graphics chip
or the main game thread is the limit. Then write what you measured into `games/<name>.md`
and into that skill.

## What is Palworld-specific

Change or replace all of these for a new game:

| What | Where |
|---|---|
| Steam app id `1623730` | `aot/ios/gfx_app.mm`, `aot/menu/CloudSaves.swift`, `aot/menu/art.sh` |
| Game folder and program name (`.../common/Palworld/Pal/Binaries/Win64/Palworld-Win64-Shipping.exe`) | `aot/ios/game.sh`, `aot/ios/gfx_app.mm`, `aot/ios/play.sh`, `aot/menu/Menu.swift`, `aot/menu/art.sh` |
| App name shown on the phone | `aot/ios/pc-build.sh` (Info.plist), `aot/menu/try.sh` |
| List of extra Windows libraries the game loads by name (`EXTRA`) | `aot/ios/game.sh` |
| Slot table of the game's x64 libraries | `aot/x64slots.json`, regenerated with `aot/x64slots.py` |
| Start options (`-nocef`), Discord handling | `aot/ios/gfx_app.mm`, `patches/wine-discord-offline.patch` |
| Menu UI, official art download | `aot/menu/` (`Menu.swift`, `Art.swift`, `art.sh`) |
| Settings list, config file folder (`AppData/Local/Pal/Saved/Config/Windows`), the game's own `pal.*` switches | `aot/menu/GameSettings.swift`, `aot/ios/look.sh` |
| Steam Cloud paths | `aot/menu/CloudSaves.swift` |
| Save tools (Palworld's save format and world rules) | `aot/save/` |
| Test robot: screen detection by pixel positions, taps, test world id, save folder | `aot/ios/play.sh`, `aot/ios/look.sh`, `aot/ios/bench.sh` |

Should carry over unchanged: `aot/record.py`, `aot/link.cpp`, `aot/starts.py`,
`aot/missing.py`, `aot/inside.py`, `aot/tables.py`, `aot/prune.py`, `aot/wine/signed.c`,
the app shell and record loop in `aot/ios/`, and the patches in `patches/`.

## Helpers that are not in the repository

`aot/ios/look.sh`, `aot/ios/bench.sh` and `aot/ios/world-loop.sh` call
`build/pg-dl/go.sh` (install, start, load the first world) and `build/pg-dl/follow.sh`
(fetch a picture and the log), and read starting config files from `build/pg-dl/cfg`
and saves from `build/save/`. `build/` is not tracked, so a fresh clone does not have
these. You need to write your own for your game and phone: `aot/ios/play.sh` and
`aot/ios/tap.sh` show how to start the game, tap and take a picture.

The on/off test switch (`MADEIRA_AB`) and the `[ab-pair]` log lines are written by the
graphics layer in `vendor/madeira-src/dxmt`, which is fetched, not tracked. Check that
your DXMT checkout has it before relying on `aot/ios/ab.py`. The changes are in `patches/current/dxmt.patch`.

## When you are done, or stuck

Add `games/<name>.md` and a row in `games/README.md`, and open a pull request. See
[CONTRIBUTING.md](../CONTRIBUTING.md).
