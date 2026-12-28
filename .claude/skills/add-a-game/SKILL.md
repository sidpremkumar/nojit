---
name: add-a-game
description: Use when someone wants to get a new Windows game running on an iPhone with this repository (ahead-of-time translation, no JIT), or to continue a half-finished port. Starts with cp -r games/_template games/<id>, drives docs/adding-a-game.md step by step with GAME=<id>, and writes the game's page in games/<id>/README.md.
---

# Add a game

You are porting a Windows game to an iPhone by translating its x86-64 code ahead of time
on a Mac, signing it into the app, and running the game's own files on Wine + DXMT. The
full method is in `docs/adding-a-game.md`; the story and numbers are in
`docs/how-we-did-it.md`. Read both before you start.

## Hard rules, before anything else

- Never commit or paste game files, translated code (`*.rec`, `*.code`, `code.bin`,
  `blocks*.dylib`, `dyn.bin`), game art, screenshots of the game, account ids, tokens,
  device ids or absolute paths from the user's machine.
- Never touch, stage or copy from `vendor/`, `build/`, `local/` or `logs/` into tracked files.
- Leave copy protection intact. The store's client checks ownership and the game's own
  protection code runs as it is. Do not remove, patch, fake or work around it. If a step
  seems to need that, stop and tell the user.
- Do not send changes to FEX-Emu upstream (see `NOTICE`).
- Personal use with the user's own copy. Never share a built app or a recording.
- Follow the `safe-device-testing` skill for every command that touches a phone or runs
  the Mac reference runner.
- Build only through `aot/ios/game.sh`. Never run `aot/ios/pc-build.sh` directly.
- Put `GAME=<id>` in front of every script once the game has its folder. Without it the
  scripts build and test Palworld.
- A game's values go into `games/<id>/game.env`, not into scripts or sources. If a script
  still names one game, move the value into `game.env` (and `games/_template/game.env`,
  with a comment) rather than editing it per game.

## Steps

Work through these in order. After each, tell the user in a line or two what happened.

1. **Give the game its folder.** `cp -r games/_template games/<id>` (`<id>`: short, lower
   case). Fill in `games/<id>/game.env`: name, Steam app id, folder under `steamapps/common`,
   program path. Every key is explained in the file; `games/palworld/game.env` is a
   filled-in one. Leave what you do not know yet empty. Check it loads:
   `GAME=<id> bash -c 'source aot/game.sh.inc && echo "$GAME_EXE_WIN"'`.

2. **Check the setup.** Apple silicon Mac, Xcode, `local.env` filled in from
   `local.env.example`, Madeira source and built libraries in `vendor/madeira-src`, a
   signing profile with the two memory permissions (`scripts/provision.sh`), `ios-deploy`.
   The README's "Build and run" lists these, including the FreeType step.

3. **Baseline with JIT.** The game must first run in stock Madeira
   (`scripts/fetch.sh`, `resign.sh`, `verify.sh`, `install.sh`; manual steps in
   `docs/handoff.md`). Record how far it gets, fps, memory, heat. If it does not reach its
   menu with JIT, stop here and report: this route will not fix that.

4. **Know what is still written for Palworld.** `docs/adding-a-game.md` has the table
   ("What is still Palworld-specific"): the menu's graphics choices, the touch controls, the
   save tools, parts of the test robot. The game starts without changing them. Change them
   only when the game needs it, and keep Palworld working (`GAME` unset must still build it).

5. **Give the game's libraries fixed addresses.** Nothing to do by hand: `aot/x64slots.py`
   writes `games/<id>/x64slots.json` on the first build and adds to it later. Never edit or
   reorder it; commit it. Libraries that should not be translated (a built-in browser, for
   example) go into `SLOTS_SKIP` in `game.env`.

6. **Find code up front.** Function tables (`aot/starts.py`, `build/aot/coverage` from
   `aot/build.sh`), the game's own libraries (`aot/x64starts.sh`), jump tables
   (`aot/tables.py`, output into `build/<id>/phone/inside.bin`), copy routines (`aot/inside.py`).
   Each script's header gives its arguments. Do not guess flags.

7. **Build.** `GAME=<id> BUILD_ONLY=1 bash aot/ios/game.sh`. Give it a time limit. The app
   lands in `build/<id>/phone/PcApp.app`.

8. **Run and record, simulator first.**
   `GAME=<id> SIM=1 QUIET=90 RECORD_MB=600 LIMIT=3600 WATCH=900 bash aot/ios/game.sh 25`
   A run that reaches untranslated code stops with exit 2567, records it, and the next
   round includes it. Exit codes of the loop are in `aot/ios/x64-record.sh`.

9. **Phone.** `GAME=<id> QUIET=40 RECORD_MB=600 LIMIT=1500 WATCH=300 bash aot/ios/game.sh 20`.
   `APP_ID` and `PHONE` work as before.
   Create the file `aot-harvest` in the app's `Documents/prefix/drive_c` for one run that
   translates all the game's libraries at once.

10. **Reach the world, then loop.** `aot/ios/world-loop.sh` repeats play, collect, rebuild,
    install. It depends on helpers under `build/pg-dl/` that are not in the repository;
    write equivalents for the new game first (see `aot/ios/play.sh` and `aot/ios/tap.sh`).
    Teach the robot the game's screens in `games/<id>/screen.py` and `games/<id>/test.env`
    (the test world's name, `TAP_<screen>`, `PLAY_GOAL`).

11. **Slow memory accesses.** After real play, `aot/ua.py build/<id>/phone <logs>` adds
    uneven accesses to `unaligned.json`; rebuild.

12. **Measure and optimise.** Use the `measure-performance` and `optimize-a-game` skills.
    Settings that proved themselves go into `game.env` (`DEFAULT_CVARS`, `SCREEN_W`,
    `SCREEN_H`, `THREAD_QOS`).

13. **Write it up.** Fill in `games/<id>/README.md` (the template has the shape;
    `games/palworld/README.md` is a full one), add a row to `games/README.md`. Give device, settings, heat state and kind of test for every
    number. Say what was not tested.

## When a run fails

Read the log before changing anything. Mask ids and tokens; never print a log whole.
Known causes are in the README under "Things that cost time":

- Black screen: often a missing Windows library with an error box nobody can see. Look
  for `[win-text]` lines, add the library to `EXTRA_DLLS` in `game.env`, rebuild.
- `FAIL: signed code could not be mapped`: iOS used an address the game needs. Start again.
- `vm_allocate ... result=3`: the memory permissions are missing from the profile.
- `CODESIGNING, Invalid Page` after replacing a Windows library: expected once; fetch
  `Documents/blocks.new`, run `aot/record.py`, rebuild.
- A log growing by hundreds of MB: something retries a write to signed code.
- A picture is not proof the game runs. A stopped game leaves its last frame on screen.
- The same stop twice with nothing new recorded: do not loop again. Find the address in the
  log and work out why it is not being translated.

## Do not

- Do not invent results. If a step was not run, say so.
- Do not edit a script while a run is using it; write a new file and rename it over.
- Do not copy simulator `rec/*.dylib` files into the phone build folder.
