#!/bin/bash
# Starts the installed game on the phone and goes to the world list, with nobody at the phone.
# usage: PHONE=... APP_ID=... [GAME=<id>] play.sh      pictures and the log go to build/pg-dl
# The screens and where to press are the game's: games/<id>/screen.py names the screen, games/<id>/test.env says where to tap.
cd "$(dirname "$0")/../.."; source local.env; export PHONE=${PHONE:-$DEVICE_UDID} APP_ID=${APP_ID:-${TEST_APP_ID:-com.example.aottest}}; D=build/pg-dl; mkdir -p $D
source aot/game.sh.inc || exit 1; EXE=$GAME_EXE_WIN
log() { rm -rf $D/u; mkdir $D/u; perl -e 'alarm shift; exec @ARGV' 25 ios-deploy --id $PHONE --no-wifi --bundle_id $APP_ID --download=/Documents/wine-log.txt --to $D/u > /dev/null 2>&1; }
L=$D/u/Documents/wine-log.txt
for n in 1 2 3 4 5; do   # iOS sometimes puts something on an address the game needs: start over
  perl -e 'alarm shift; exec @ARGV' 40 xcrun devicectl device process launch --terminate-existing ${ENV:+--environment-variables "$ENV"} --device $PHONE $APP_ID "$EXE" > /dev/null 2>&1 || { echo "launch failed"; exit 1; }
  T=$SECONDS; sleep 4; log; grep -aqE "is taken|could not be mapped" $L || break; echo "address clash, again"
done
# what <picture>: which screen this is (game-specific: games/<id>/screen.py)
what() { python3 "$GAME_FOLDER/screen.py" what $1; }
# The home screen can look like the menu, so ask the phone whether the game is still open.
running() { perl -e 'alarm shift; exec @ARGV' 15 xcrun devicectl device info processes --device $PHONE > $D/procs.txt 2>/dev/null || return 0; grep -q "/AotTest" $D/procs.txt; }
while [ $((SECONDS - T)) -lt ${LIMIT:-240} ]; do
  running || { echo "$((SECONDS - T))s: the game has closed"; break; }
  [ $((++looks % 8)) != 0 ] || { log; grep -aq "exited with" $L && break; }
  bash aot/ios/tap.sh - - $D/now.png; w=$(what $D/now.png); [ "$w" = "$last" ] || echo "$((SECONDS - T))s: $w"; last=$w
  [ -z "$w" ] || [ "$w" != "$PLAY_GOAL" ] || exit 0
  v=TAP_$w; p=${!v:-}; [ -n "$p" ] || { sleep 2; continue; }      # TAP_<screen>="x y" in test.env; a screen without one is waited out
  WAIT=2 bash aot/ios/tap.sh $p $D/now.png
done
log; grep -a -E "\[aot\] stopped|exited with" $L | cut -c1-140; echo "did not reach the world list"; exit 1
