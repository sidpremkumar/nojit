---
name: measure-performance
description: Use before quoting any frame rate or claiming a speed-up or slow-down for a game in this repository. Explains how to run a fair test on the phone, what the bench output means, how to count work per frame, and how to run on/off tests inside one run.
---

# Measure performance

The main lesson of this project: **two identical runs can differ by up to 15%**. Heat,
scenery and wandering creatures all move the number. Plan every measurement around that.

Follow the `safe-device-testing` skill for every phone command.

Before trying anything, read `games/<id>/TRIED.md`: it lists every experiment for that game in time order, with how it
went. After every experiment, add a row to it, also when it gave nothing.

## Rules

1. Start only on a cool phone. iOS slows the fast cores from about 3.9 to 1.3 GHz when hot.
   One build measured 17.8 fps and then 14.5 seven minutes later.
2. Compare at the same graphics settings, same world, same spot, same walk.
   A fresh copy of a game starts on High.
3. Never trust a difference of a few percent between two separate runs. Say "no worse" or
   "unclear". Only an on/off test inside one run, or many runs, shows a small gain.
4. Always quote fps with **device + settings + heat state + kind of test** (single run or
   on/off). With frame generation on, say whether frames are real or shown.
5. Check the picture as well as the number. A stopped game leaves its last frame on
   screen, and one record run (33.3 fps) turned out to draw the wrong ground.
6. Change one thing at a time.

## The bench script

```bash
PHONE=<udid> APP_ID=<id> aot/ios/bench.sh name Low
PHONE=<udid> APP_ID=<id> WORLD=crowd SECS=60 aot/ios/bench.sh name Low "sg.EffectsQuality=0"
```

Read its header for all options (`WORLD`, `WALK`, `MOVES`, `SECS`, `COOL`, `HEAT`,
`SPOT`, `START`, `ENV`). What it does:

- Puts the same saved starting spot and world rules back, so every test starts alike.
- Waits until the phone reports cool (at most an hour, checking every two minutes with
  the game closed), then rests `COOL` seconds more (default 180).
- Loads the world through `aot/ios/look.sh`, walks, measures the last `SECS` seconds.
- Closes the game when it ends, whatever happened.
- Prints one line and appends it to `docs/bench.tsv`.

Columns of `docs/bench.tsv`: when, test name, world, settings, fps, slowest 5% fps,
memory MB, "slowed by iOS" (how often the log said iOS kept the fast cores back).

If the game stopped, it prints "the game stopped" and gives **no number** (exit 4).
Never substitute a number from a picture or a partial log.

`bench.sh` and `look.sh` take `GAME=<id>` (default: Palworld). The test world's name and
the screen detection come from `games/<id>/test.env` and `games/<id>/screen.py`; the
world's file names, the settings files and one picture check are still Palworld's, and
both scripts use helpers under `build/pg-dl/` that are not in the repository. For another
game, write the equivalents first and keep the same discipline:
same start, cool phone, fixed length, game closed afterwards.

`aot/ios/look.sh name High "r.X=0"` loads the world with given settings and takes a
picture. `sg.*` and `gus.*` go to GameUserSettings.ini, the rest to Engine.ini.

## Work per frame

fps swings with heat. Work per frame hardly does.

```bash
python3 aot/ios/perframe.py build/pg-dl/look/<name>.log
```

It prints fps, and per frame: million instructions, ms of processor time, share on the
fast cores, energy in mJ, plus cores used and watts. Use it to compare builds. Note that
fewer instructions did not always mean less time: once 20% fewer instructions gave 1%
less time, because the cost was waiting on memory.

`python3 aot/ios/clocks.py log` shows, per 10 seconds, how fast iOS let the cores run,
and prints the `[heat]` lines. Read it before explaining any slow result.

## On/off tests inside one run

This is the only kind of test that counts for small effects. One change is taken away
for a few seconds, put back, and so on, inside a single run. Heat and scenery cancel out.

- The switch is the environment variable `MADEIRA_AB`, read by the phone half of the
  graphics layer (`vendor/madeira-src/dxmt/src/winemetal/unix/winemetal_unix.c`). Read
  that file for the names it accepts; do not guess them. It writes `[ab-pair]` lines.
- Environment reaches the game through `ENV='{"NAME":"value"}'` (see `aot/ios/play.sh`).
- Read the result with:

```bash
python3 aot/ios/ab.py build/pg-dl/look/<name>.log        # last 18 pairs by default
```

It prints, for ms per frame, GPU ms per frame, instructions and energy: the mean with and
without, what the change saves, the standard error, and **"not certain"** when the saving
is under two standard errors. Report "not certain" as not certain. It needs at least 5 pairs.

For a setting that is not wired into `MADEIRA_AB`, use many pairs of runs, alternate the
order, and report the spread.

## Finding where time goes

- `aot/ios/profile.py export.xml` sums a Time Profiler export by thread, library and
  function. `aot/ios/hot.py` matches an export with the translated libraries to name the
  game's functions. Both take an `xctrace export` of the `time-profile` table; see their
  headers. The script that made the exports is not in the repository.
- Graphics chip or processor? See the `optimize-a-game` skill, "Find the limit first".

## Reporting

Write results as a table with a conditions column. Example:

| What | Result | Conditions |
|---|---|---|
| Quiet spot | 42.7 real fps | iPhone 16 Pro Max, Low, rested, normal world, one run |

Then add them to `games/<id>/README.md`. Include the runs that showed nothing.
