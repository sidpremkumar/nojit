# nojit

Run Windows PC games on an iPhone without JIT, by translating their code ahead of time on a Mac.

The first game is Palworld: its own Windows (Steam) files run on an iPhone **without JIT,
VPN or a debugger**. The x86-64 code is translated ahead of time on a Mac and signed into
the app, the way any iOS app's code is signed.

Blog post: <https://sidpremkumar.com/blog/palworld-iphone/>

Built on [Madeira](https://github.com/willfaust/Madeira), which brings together
[FEX](https://github.com/FEX-Emu/FEX) (x86-64 to ARM64), [Wine](https://www.winehq.org/)
(Windows) and [DXMT](https://github.com/3Shain/dxmt) (Direct3D to Metal) on iOS. This
project would not exist without them. Licences are in [NOTICE](NOTICE).

## Supported games

| Game | Status | Device | Folder |
|---|---|---|---|
| Palworld (Steam) | Playable in single player, from launch into the world | iPhone 16 Pro Max | [games/palworld](games/palworld/README.md) |

Every game has one folder under [games/](games/README.md). Its `game.env` is a plain
`KEY=value` file that the scripts read: the game's name, Steam app id, program path, start
options, the Windows libraries it needs by name and its default settings. The build turns it
into the app's name and the values compiled into the app, so no script or source file names
a game. `GAME=<id>` picks the folder; without it the scripts use `palworld`. The folder's
`README.md` is the game's page: how far it gets and what was measured.

## Add your game

This repo is meant to be built on: make an app for your own game, write your own agent skill, and send either back. See [CONTRIBUTING.md](CONTRIBUTING.md).

Copy the template, fill it in, build:

```bash
cp -r games/_template games/<id>      # then edit games/<id>/game.env: every key is explained in it
GAME=<id> BUILD_ONLY=1 bash aot/ios/game.sh
```

We want more games here. [CONTRIBUTING.md](CONTRIBUTING.md) has the rules and how to send
a result. [docs/adding-a-game.md](docs/adding-a-game.md) is the step-by-step method, mapped
to the scripts. [games/](games/README.md) lists each game and its status. If you use Claude
Code, the skills in [.claude/skills/](.claude/skills/) (`add-a-game`, `measure-performance`,
`optimize-a-game`, `safe-device-testing`) walk through the work and are updated as people
learn more. A report of a game that only half works is welcome.

**Personal use, with your own copy.** A built app contains translated game code:
never share it, `build/`, `local/` or any recording. Game files, signed builds and
logs are gitignored.

Full write-up with numbers: [docs/how-we-did-it.md](docs/how-we-did-it.md). Earlier visual
report (26 December only): [docs/report.html](docs/report.html). Where this started:
[docs/handoff.md](docs/handoff.md).

**What this repository is.** A write-up of a method, and the tools that carry it out.
It is not a ready-made port. The game-specific addresses in `games/<id>/x64slots.json`
belong to one build of the game; another build or another game needs its own.

### Using this for another game

General (should carry over):

- Recording and signing translated code: `aot/record.py`, `aot/link.cpp`, `aot/starts.py`,
  `aot/missing.py`, `aot/inside.py`, `aot/tables.py`, `aot/wine/signed.c`.
- The app shell, build scripts and record loop in `aot/ios/`.
- The patches to Madeira, FEX and Wine in `patches/`.

Per game, in `games/<id>/` (copy `games/_template`):

- `game.env`: Steam app id, game folder and program, start options, extra Windows libraries,
  default picture size and engine settings, build folders.
- `test.env` and `screen.py`: the test world and screen detection for the test robot.
- `x64slots.json`: the slot table, written by `aot/x64slots.py` on the first build.

Still written for Palworld in shared code (replace for another game):

- The graphics choices in the menu (`aot/menu/GameSettings.swift`, and their rows in
  `aot/menu/Menu.swift`) and the touch controls (`aot/menu/Controls.swift`).
- The save tools in `aot/save/`.
- Hand-tuned replacements for a game's busiest loops are possible, but none are included here.

The full list and the steps are in [docs/adding-a-game.md](docs/adding-a-game.md).

## Where it stands (2026-12-27)

**Palworld runs from launch into the world on an iPhone 16 Pro Max as signed code: no JIT,
VPN or debugger.**

| Piece | State |
|---|---|
| Launch, Steam sign-in, menu, new world, character, opening scene, world | Works |
| Menu | 60 fps; 29 s from launch |
| World, High settings, 1280x720 | About 9 fps |
| World, Low settings, 60% resolution, 3x wild pals | 17.8 fps after walking outdoors, slowest 5% at 15.6 (`docs/bench.tsv`) |
| Memory in the world | 4.2 GB of the 6 GB iOS allows |
| Going on playing in the world | One full run (walk outdoors, about 2 minutes) without a stop. New places can still reach code that isn't translated and end the game |
| High settings | Trees and mountains in the distance are black while shadows are on Medium or High. Low is right |
| Sound, long sessions, a big base | Not tested |
| Online play | Shows "network error" at start; single player is unaffected |
| Game on the Duo | Not measured with this build |

## How it works

- **Wine (ARM64EC)** provides Windows. Its libraries are native ARM code.
- **FEX** translates x86-64 to ARM64. Here it runs in two modes:
  - *recording*: a run notes every block of code it had to translate;
  - *signed*: those blocks are built into `blocksN.dylib` libraries, signed with the app.
- **DXMT** turns Direct3D 11 into Metal.
- A run that reaches code with no signed translation stops (exit 2567), records it,
  and the next build includes it. `aot/ios/x64-record.sh` repeats that until nothing
  is new.

[Madeira](https://github.com/willfaust/Madeira) 0.3.3 is the base; our changes to it
and to FEX and Wine are in `patches/`. Never send them upstream: FEX does not accept
AI-written code.

## Build and run

Needs: Apple silicon Mac, Xcode, the Madeira source in `vendor/madeira-src` with its
toolchains and built libraries, your own copy of the game's files in `local/madeira-data`, and
`local.env` (copy `local.env.example`). The commands below build Palworld; put `GAME=<id>` in
front for another game folder.

Windows text needs FreeType. These mark the Mac's Homebrew copies (`freetype`, `libpng`,
`brotli`) as iOS libraries; without them the app builds with no fonts:

```bash
mkdir -p build/freetype && for f in freetype/lib/libfreetype libpng/lib/libpng16 brotli/lib/libbrotlidec brotli/lib/libbrotlicommon; do python3 aot/retag.py /opt/homebrew/opt/$f.a build/freetype/${f##*/}.a 2; done
```

Phone (unlocked, plugged in, game files already copied to the app):

```bash
QUIET=40 RECORD_MB=600 LIMIT=1500 WATCH=300 bash aot/ios/game.sh 20
```

iOS Simulator (`SIM=1`):

```bash
SIM=1 QUIET=90 RECORD_MB=600 LIMIT=3600 WATCH=900 bash aot/ios/game.sh 25
```

Build the phone app without installing it:

```bash
BUILD_ONLY=1 bash aot/ios/game.sh
```

A second phone, signed as an App ID whose profile has the memory permissions (here
Madeira's, on a phone that does not have Madeira):

```bash
APP_ID=<that App ID> PHONE=<its UDID> QUIET=40 RECORD_MB=600 LIMIT=1500 WATCH=300 bash aot/ios/game.sh 20
```

Play it with nobody at the phone, after installing. `play.sh` goes to the world list,
`tap.sh x y picture.png` presses a point (1280x720) and takes a picture:

```bash
APP_ID=<that App ID> PHONE=<its UDID> bash aot/ios/play.sh
```

Tapping the app's icon runs a small test scene, not the game. The game starts when the
app is launched with the program's path, as these scripts do.

Test the world with nobody at the phone (each prints one line; pictures and logs in `build/pg-dl/look`):

| Script | What it does |
|---|---|
| `aot/ios/look.sh name High "r.X=0"` | Loads the first world with these graphics settings, takes a picture and checks the view for black |
| `aot/ios/bench.sh name Low` | Speed test: same world, walk and time. Adds a line to `docs/bench.tsv`. `WORLD=crowd` uses other world rules |
| `aot/ios/world-loop.sh name Low` | Plays, translates what was missing, rebuilds and installs, until a whole run finishes |
| `aot/ios/tap.sh key:87 3000 x.png` | Holds a key (87 = W) for 3 seconds |

`aot/save/` reads and changes saves of your own single-player test world. `unpack.c` uses the
decompressor in your copy of the game; `setopt.py` changes the world's rules; `pack.py` writes it back.

`WATCH` is how long one run may take, `LIMIT` how long the whole loop may take.

## Layout

| Path | What |
|---|---|
| `games/<id>/` | One folder per game: `game.env` (what the scripts read), its page, its slot table |
| `aot/game.sh.inc` | Reads `games/$GAME/game.env` for every script, and writes the values the app is compiled with |
| `aot/record.py` | Turns a run's recordings into signable libraries |
| `aot/link.cpp` | Joins translated pieces directly to each other before signing |
| `aot/starts.py`, `aot/missing.py`, `aot/inside.py` | Choose what to translate up front |
| `aot/prune.py`, `aot/x64slots.py` | Keep every Windows library at a fixed address |
| `aot/wine/signed.c` | Loads the signed libraries at run time |
| `aot/ios/` | The iOS app, build scripts and the record loop |
| `aot/steam/` | Sign-in sheet and the in-process Steam host |
| `aot/guard.py` | Time and memory limit for the Mac reference runner. Always use it: a bare run once crashed the Mac |
| `patches/` | Changes to Madeira, FEX and Wine |
| `scripts/` | Install the stock Madeira release (the earlier JIT route) |

## Things that cost time, so you don't repeat them

- **Misaligned loads and stores.** FEX's ordered instructions fault on addresses that
  aren't aligned. With a JIT it patches them once; signed code can't be patched, so
  every access went through an exception (about 3.9 million before the first frame).
  `record.py` now rewrites each faulting spot to a plain access plus a memory barrier.
- **Library addresses depend on size and order.** Rebuilding one DLL can move the
  others, and their recordings are then dropped.
- **Computed jumps** in the C runtime's copy routines: `aot/inside.py` marks every
  instruction of those functions as a starting point.
- **Sound plugins** load late and one by one. Creating the file `aot-harvest` in the
  app's `Documents/prefix/drive_c` translates all the game's libraries in one run.
- **A missing Windows library can look like a black screen.** The Discord SDK needs
  `avrt.dll` and `qwave.dll`; without them the game waited on an error box nobody could
  see. Window and box texts are logged as `[win-text]`.
- **The built-in browser stays out.** `libcef.dll` holds more code than the game and runs
  much of it as it loads, one new piece per run. The app starts Palworld with `-nocef`
  and tells Windows not to load the library.
- **The Discord library ends the whole game** (`abort`) after reaching its server. The app
  answers Discord's addresses as if offline.
- **Big libraries land on addresses Windows needs later.** `signed.c` holds them while
  the translated code loads.
- **A phone app needs Apple's two memory permissions** (increased memory limit, extended
  virtual addressing). Without them the largest translated library (1.2 GB) cannot be
  loaded (`vm_allocate ... result=3`). The simulator does not care, so it hides this.
- **Don't copy `rec/*.dylib` from the simulator's build folder to the phone's.** They are
  marked for the simulator and look up to date; delete them so they are rebuilt.
- **Jumps between translated pieces must be joined before signing.** FEX rewrites each jump
  the first time it is used. Signed code can't be rewritten, so every jump went through a
  lookup behind one lock, and all cores queued for it. `aot/link.cpp` resolves them at build
  time: menu 28 to 60 fps, character screen 1.4 to 5.5 fps.
- **Set what Madeira's app sets.** Its fast thread sync, disk-backed memory and halved
  textures are switched on by its app, not by Wine. Without them the world passed 6 GB and
  iOS closed the app.
- **A flooded log looks like a frozen phone.** Discord's SDK patches a Windows function;
  signed code can't be written, so the write was retried for ever and the log grew by
  hundreds of MB. Asking for writable access to signed code is now refused.
- **Compare speed at the same graphics settings.** A fresh copy of the game starts on High.
- **Build only through `aot/ios/game.sh`.** Running `pc-build.sh` directly builds for the
  test scene: it leaves out about 80 libraries and drops recordings.
- **Don't copy `build/wine/pe` DLLs next to the game.** They are the wrong processor type.
- **`FAIL: signed code could not be mapped`** means iOS put something on an address the game
  needs. Start the app again; `play.sh` does so by itself.
- **Read jump tables from the files.** A switch or a copy routine jumps through a table, and
  each entry never used before stopped the game and cost a round of 4 minutes. `aot/tables.py`
  reads them all (10,859 places at once). Put its output into `build/pg/inside.bin`, rebuild,
  and do one run with `aot-harvest`.
- **A picture from the phone is not proof the game is running.** A stopped game leaves its last
  frame on the screen. `bench.sh` checks the log and gives no number then.
- **Palworld's developer commands** (`SpawnMonster`, `BuildDebugBaseCamp`) are empty in the
  released game. Change the test world's save instead.
- **One thread read the clock 5 million times a second** while waiting for the graphics chip.
  `MADEIRA_QPC_SPIN_RELIEF` makes it nap.
- **Our DXMT is older than the one in the Madeira 0.3.3 app**: the switches from
  `build/dxmt-patches` are not in our `d3d11.dll`. Its source is not in the checkout.
- **Don't edit a script while a run uses it.** bash reads it as it goes. Write a new file and
  rename it over the old one.
- **After replacing a Windows library, expect one crash and collect from it.** Its x64 entry stubs have no
  recording yet. The to-do list translates them in memory, so "record and stop" does not trigger and iOS kills
  the app ("CODESIGNING, Invalid Page"). `Documents/blocks.new` still holds them: download it, run `record.py`, rebuild.
- **Heat changes the numbers.** 17.8 fps fell to 14.5 over seven minutes. `bench.sh` rests the phone for three
  minutes first, and the log says `[heat] cool/warm/hot`.
- Graphics layer: `aot/graphics/build.sh install` builds DXMT (Madeira 0.3.3's version); the earlier files are in `build/dxmt/before`.

## License

The original files are under the PolyForm Noncommercial License 1.0.0: see [LICENSE](LICENSE).
Patches, `aot/steam/` and everything fetched into `vendor/` keep their upstream licences: see
[NOTICE](NOTICE). Commercial use of the original parts is reserved to the author.
