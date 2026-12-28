---
name: safe-device-testing
description: Use before running anything on a connected iPhone, fetching files or logs from it, or running the Mac reference runner (run-x64, aot/test.sh, aot/ref.py). Rules that protect the phone, the Mac and the user's private data.
---

# Safe device testing

Each of these rules exists because breaking it went wrong once. Follow them even when
it costs time.

## The phone

1. **Never test on a hot phone.** Start a test only when iOS reports the phone as cool.
   Tests once ran back to back for about an hour while iOS rated the phone "very hot";
   the warning was in the logs, unread. Heat is hard on the phone and distorts every
   number.
   - `aot/ios/bench.sh` waits for cool by itself (up to an hour). Do not bypass the wait.
     `HEAT=warm` loosens it; use it only if the user asks.
   - The app writes `[heat] cool/warm/hot` lines to its log. Read them in every run's log
     before explaining a slow result. `python3 aot/ios/clocks.py log` prints them.
   - Launching the app with the argument `heat` writes the state to `Documents/heat.txt`
     without starting the game (this is what `bench.sh` does).

2. **Close the game after every run.** A game left open keeps heating the phone.
   `bench.sh` closes it on exit. If you start the game another way (`aot/ios/play.sh`,
   `aot/ios/game.sh`), close it yourself when done, and confirm it is closed.

3. **Do not run tests back to back without a rest.** `bench.sh` rests 180 seconds
   (`COOL`) after the phone is cool. Keep that.

4. **Give every command a time limit.** Phone commands can hang for good. The scripts
   wrap them like this:
   `perl -e 'alarm shift; exec @ARGV' 30 xcrun devicectl ...`
   Do the same for anything you run by hand. For loops, set `WATCH` (one run) and `LIMIT`
   (whole loop) as the README shows.

5. **Use USB file transfer.** The scripts use `ios-deploy --no-wifi`; the network channel
   sometimes slows to a crawl.

6. **Do not copy whole Documents folders off the phone.** They hold the game's files (tens of GB) and the user's Steam data. Fetch single files by path, as `aot/ios/play.sh` does
   for `Documents/wine-log.txt`.

7. **Do not edit a script while a run uses it.** bash reads it as it goes. Write a new
   file and rename it over the old one.

8. **Only test worlds.** Save tools in `aot/save/` are for a throwaway single-player
   world. Do not change the user's real saves. Do not start a Steam Cloud copy unless the
   user asks.

## Logs and private data

- **Never print a log whole.** Logs are large and contain Steam account names, ids and
  tokens. Use `grep -a` for the lines you need and cut their length.
- **Mask ids and tokens** in anything you show or write to a tracked file: long digit
  runs, anything with "steamid", "account" or "token", device ids, bundle ids.
  A filter like `grep -a -v -i -E "[0-9]{16,}|steamid|account|token"` is a reasonable start.
- Never put a device id, account name or absolute path from the user's machine into a
  tracked file, an issue, a pull request or a request to an outside service.
- Screenshots of the game show the Steam name on the menu and are the game's art. Keep
  them in `build/`. Never commit them.

## The Mac

- **The reference runner must go through `aot/guard.py`.** A bare run of `run-x64` once
  grew to about 9 GB and the Mac panicked. `aot/guard.py SECONDS command...` kills the
  whole process group on a time limit or when free memory drops by more than 10 points.
- Use `aot/test.sh program.exe starts.bin`, which runs both sides under the guard, or
  `aot/ref.py`, which starts each part under it. Never call `build/aot/run-x64` directly
  on many cases.

## Builds

- Build only through `aot/ios/game.sh` (`BUILD_ONLY=1` to build without installing).
  `aot/ios/pc-build.sh` run directly builds the test scene, leaves out about 80 libraries
  and drops recordings.
- A built app contains translated game code. It stays on the user's machine and phone.

## Before you say a test is done

- The game is closed.
- You read the `[heat]` lines.
- The log shows the game was still running at the end (no `Windows process exited`).
- Nothing private is in what you are about to show or commit.
