#!/bin/bash
# Build, run on the phone, collect newly generated code, and repeat until nothing is new.
# Stops after LIMIT seconds (default 20 minutes) so whoever started it gets to look.
# Exit: 0 program finished, 1 a step failed, 3 nothing new, 4 time or round limit reached.
cd "$(dirname "$0")/../.."
export O=${O:-build/ec} BUILD=${BUILD:-aot/ios/x64-build.sh}; LIMIT=${LIMIT:-1200}
for i in $(seq ${1:-1}); do
  [ $SECONDS -ge $LIMIT ] && { echo "stopped: time limit"; exit 4; }
  echo "round $i at $(date +%H:%M:%S)"
  bash $BUILD > $O/app-build.log 2>&1 || { tail -5 $O/app-build.log; exit 1; }
  bash aot/wine/x64-run.sh > $O/run.log 2>&1 || { cat $O/run.log; exit 1; }
  tail -1 $O/run.log
  python3 aot/record.py $O; new=$?
  grep -aqE "NO ARENA RESERVED|^\[app\] FAIL: signed code could not be mapped|^\[signed\] dlopen" $O/wine-log.txt && { echo "no room for the emulator this launch: again"; continue; }
  at=$(grep -ao "stopped at code not signed yet: [0-9a-f]*" $O/wine-log.txt | tail -1)
  [ -n "$at" ] && { echo "$at"; [ "$at" = "${before:-}" ] && { echo "stopped: same place twice"; exit 3; }; before=$at; }
  ended=$(grep -a "\[app\] Windows process exited" $O/wine-log.txt) && echo "$ended"
  [ $new = 3 ] && { [ -n "$ended" ] && exit 0; echo "stopped: nothing new to record"; exit 3; }
  [ $new = 0 ] || exit 1
done
echo "stopped: round limit"; exit 4
