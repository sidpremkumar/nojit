---
name: add-a-game
description: Use when someone wants to get a new Windows game running on an iPhone with this repository (ahead-of-time translation, no JIT), or to continue a half-finished port. Drives docs/adding-a-game.md step by step and writes the game's page under games/.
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

## Steps

Work through these in order. After each, tell the user in a line or two what happened.

1. **Check the setup.** Apple silicon Mac, Xcode, `local.env` filled in from
   `local.env.example`, Madeira source and built libraries in `vendor/madeira-src`, a
   signing profile with the two memory permissions (`scripts/provision.sh`), `ios-deploy`.
   The README's "Build and run" lists these, including the FreeType step.

2. **Baseline with JIT.** The game must first run in stock Madeira
   (`scripts/fetch.sh`, `resign.sh`, `verify.sh`, `install.sh`; manual steps in
   `docs/handoff.md`). Record how far it gets, fps, memory, heat. If it does not reach its
   menu with JIT, stop here and report: this route will not fix that.

3. **List what is game-specific.** `docs/adding-a-game.md` has the table. Find every place
   with: `grep -rn "1623730\|Palworld\|/Pal/" aot scripts`. There is no single config file;
   each place must be changed. Make the smallest change that works, and keep the Palworld
   values easy to restore (the user may maintain both).

4. **Give the game's libraries fixed addresses.** `aot/x64slots.json` holds Palworld's.
   For a new game start from an empty table; `aot/x64slots.py` fills it when the build runs
   with `X64DIR` set (as `aot/ios/game.sh` does). Add libraries that should not be
   translated (a built-in browser, for example) to its `SKIP` list.

5. **Find code up front.** Function tables (`aot/starts.py`, `build/aot/coverage` from
   `aot/build.sh`), the game's own libraries (`aot/x64starts.sh`), jump tables
   (`aot/tables.py`, output into `build/pg/inside.bin`), copy routines (`aot/inside.py`).
   Each script's header gives its arguments. Do not guess flags.

6. **Build.** `BUILD_ONLY=1 bash aot/ios/game.sh`. Give it a time limit.

7. **Run and record, simulator first.**
   `SIM=1 QUIET=90 RECORD_MB=600 LIMIT=3600 WATCH=900 bash aot/ios/game.sh 25`
   A run that reaches untranslated code stops with exit 2567, records it, and the next
   round includes it. Exit codes of the loop are in `aot/ios/x64-record.sh`.

8. **Phone.** `QUIET=40 RECORD_MB=600 LIMIT=1500 WATCH=300 bash aot/ios/game.sh 20`.
   Create the file `aot-harvest` in the app's `Documents/prefix/drive_c` for one run that
   translates all the game's libraries at once.

9. **Reach the world, then loop.** `aot/ios/world-loop.sh` repeats play, collect, rebuild,
   install. It depends on helpers under `build/pg-dl/` that are not in the repository and
   on Palworld's screen layout; write equivalents for the new game first (see
   `aot/ios/play.sh` and `aot/ios/tap.sh`).

10. **Slow memory accesses.** After real play, `aot/ua.py build/pg <logs>` adds uneven
    accesses to `unaligned.json`; rebuild.

11. **Measure and optimise.** Use the `measure-performance` and `optimize-a-game` skills.

12. **Write it up.** Create `games/<name>.md` in the shape of `games/palworld.md`, add a
    row to `games/README.md`. Give device, settings, heat state and kind of test for every
    number. Say what was not tested.

## When a run fails

Read the log before changing anything. Mask ids and tokens; never print a log whole.
Known causes are in the README under "Things that cost time":

- Black screen: often a missing Windows library with an error box nobody can see. Look
  for `[win-text]` lines.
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
