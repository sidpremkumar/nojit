#!/bin/bash
# Installs the x64 test app on the phone, runs it and fetches its log.
# Files go over plain USB (ios-deploy): devicectl's network channel to the phone sometimes
# slows to a crawl and an install then takes 15 minutes or more instead of 3 seconds.
# Every phone command has a time limit and is retried, so nothing can hang for good.
cd "$(dirname "$0")/../.."
source local.env
# PHONE=<UDID>: another phone than the one in local.env. If ios-deploy cannot see it (it needs "Trust
# This Computer" on the phone), files go through devicectl, which can freeze until the cable is replugged.
# Another App ID (see pc-build.sh) may only go to the phone named in PHONE, never the one in local.env.
[ -z "${APP_ID:-}" ] || [ -n "${SIM:-}" ] || [ "${PHONE:-$DEVICE_UDID}" != "$DEVICE_UDID" ] || [ "$APP_ID" != "${BUNDLE_ID:-com.example.madeira}" ] || { echo "APP_ID $APP_ID is the real Madeira on this phone: refused"; exit 1; }
DEVICE_UDID=${PHONE:-$DEVICE_UDID}
ID=${APP_ID:-${TEST_APP_ID:-com.example.aottest}}; O=${O:-build/ec}
# SIM=1: the iOS Simulator instead of the phone. SIMID picks the device.
SIMID=${SIMID:-booted}
[ -z "${SIM:-}" ] || O=${GAME_BUILD_SIM:-build/sim}     # game.sh names the game's own folder
SLOW=; if [ -n "${PHONE:-}" ] && [ -z "${SIM:-}" ]; then
  perl -e 'alarm shift; exec @ARGV' 20 ios-deploy -c --no-wifi -t 6 2>/dev/null | grep -q "Found $PHONE" || SLOW=1
fi
rm -f $O/wine-log.txt $O/blocks.new    # never leave an old log behind to be read as this run's
try() {   # try <seconds> <command...>
  local limit=$1 i; shift
  for i in 1 2 3; do
    out=$(perl -e 'alarm shift; exec @ARGV' $limit "$@" 2>&1) && return 0
    echo "attempt $i failed: $1 $2 $3 $4"; [ $i = 3 ] || sleep 5
  done
  echo "$out" | grep -E 'ERROR|Reason|reason' | head -3; echo "$out" | tail -2; return 1
}
if [ -n "${SIM:-}" ]; then
  [ "${1:-}" = noinstall ] || try 180 xcrun simctl install $SIMID $O/PcApp.app || exit 1
elif [ "${1:-}" = noinstall ]; then :
elif [ -n "$SLOW" ]; then
  try 300 xcrun devicectl device install app --device "$DEVICE_UDID" $O/PcApp.app || exit 1
else
  D=$O/deltas${PHONE:+-$PHONE}; mkdir -p $D   # remembers what is on the phone, so only changed files are sent
  try 400 ios-deploy --id "$DEVICE_UDID" --no-wifi --app_deltas $D --bundle $O/*.app || exit 1
fi
start() {   # start the app with these arguments, closing it first if it is open
  if [ -n "${SIM:-}" ]; then try 60 xcrun simctl launch --terminate-running-process $SIMID $ID "$@"
  else try 40 xcrun devicectl device process launch --terminate-existing --device "$DEVICE_UDID" $ID "$@"; fi
}
start ${ARGS:+"$ARGS"} ${ARG2:+"$ARG2"} || exit 1
# Watch the log until the Windows program ends, or the log stops growing (the app has died;
# a living one writes several lines a second), or LIMIT seconds pass.
# get <file> [seconds]: reading runs at about 6 MB/s, so a whole-game recording takes minutes.
get() { [ -z "${SIM:-}" ] || { cp -c "$(xcrun simctl get_app_container $SIMID $ID data)/Documents/$1" $O/$1; return; }
  rm -rf $O/fetch; mkdir -p $O/fetch
  [ -z "$SLOW" ] || { try ${2:-60} xcrun devicectl device copy from --device "$DEVICE_UDID" --domain-type appDataContainer \
    --domain-identifier $ID --source Documents/$1 --destination $O/fetch/$1 && mv $O/fetch/$1 $O/$1; return; }
  try ${2:-60} ios-deploy --id "$DEVICE_UDID" --no-wifi --bundle_id $ID --download=/Documents/$1 --to $O/fetch && mv $O/fetch/Documents/$1 $O/$1; }
SECONDS=0; last=-1; quiet=0; end="time limit"
while [ $SECONDS -lt ${WATCH:-300} ]; do
  sleep 3; get wine-log.txt 30 || {   # it cannot be read in time: the game is flooding it. Keep the start.
    [ -s $O/fetch/Documents/wine-log.txt ] || { echo "log not fetched, still watching"; continue; }
    head -c 30000000 $O/fetch/Documents/wine-log.txt > $O/wine-log.txt; end="log flooded"; break; }
  grep -aq "Windows process exited" $O/wine-log.txt && { end="program ended"; break; }
  # It saved the code it needs but froze while closing: nothing more will come.
  grep -aq "stopped at code not signed yet" $O/wine-log.txt && { sleep 3; get wine-log.txt; end="stopped for new code"; break; }
  grep -aq "^\[app\] FAIL" $O/wine-log.txt && { end="app could not start"; break; }
  # A quiet stretch is not a death: the emulator logs nothing while it works through a long list.
  now=$(wc -c < $O/wine-log.txt); if [ $now = $last ]; then quiet=$((quiet+1)); else quiet=0; fi; last=$now
  [ $quiet -ge ${QUIET:-7} ] && { end="app died"; break; }
done
# A program that died left its recording file at full size: have the app cut it (a second or so).
if [ "$end" != "program ended" ]; then
  start trim || exit 1; sleep 2
fi
[ "$end" != "program ended" ] && cp $O/wine-log.txt $O/died-log.txt   # kept: the next round overwrites the log
get blocks.new 400 || exit 1
echo "$end after ${SECONDS}s, $(wc -l < $O/wine-log.txt) log lines"
