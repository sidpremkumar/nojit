#!/bin/bash
# Play the test world until it needs no code that isn't translated yet: play, collect what was missing, rebuild, install, again.
#   PHONE=<udid> APP_ID=<id> [GAME=<id>] [ROUNDS=12] [bench.sh settings: WORLD WALK SECS] world-loop.sh name High|Low
# exit 0: a whole run without stopping; 1: a step failed; 3: the same stop twice with nothing new; 4: out of rounds
set -u; cd "$(dirname "$0")/../.."; source aot/game.sh.inc || exit 1; O=$GAME_BUILD; export PHONE APP_ID; prev=""
lim(){ perl -e 'alarm shift; exec @ARGV' "$@"; }
for r in $(seq 1 ${ROUNDS:-12}); do
  echo "== round $r $(date +%T)"; bash aot/ios/bench.sh "$@"; e=$?
  L=build/pg-dl/look/$1.log; [ $e = 4 ] || [ $e = 0 ] || { lim 40 bash build/pg-dl/follow.sh 1 0 >/dev/null 2>&1; cp build/pg-dl/u/Documents/wine-log.txt $L; grep -a -q "exited with 2567" $L || { echo "failed for another reason"; exit 1; }; }
  cp $L $O/wine-log.txt
  lim 30 xcrun devicectl device process launch --terminate-existing --device $PHONE $APP_ID trim >/dev/null 2>&1; sleep 3
  T=$(mktemp -d); lim 60 ios-deploy --id $PHONE --no-wifi --bundle_id $APP_ID --download=/Documents/blocks.new --to $T >/dev/null 2>&1
  [ -s $T/Documents/blocks.new ] || { echo "no recording came back"; exit 1; }
  cp $T/Documents/blocks.new $O/blocks.new; rm -rf $T; out=$(python3 aot/record.py $O 2>&1); echo "$out" | tail -3
  [ $e = 0 ] && { echo "whole run finished"; exit 0; }
  n=$(echo "$out" | sed -n 's/.*recorded \([0-9]*\) new block.*/\1/p'); [ "${n:-0}" = 0 ] && [ "$prev" = 0 ] && exit 3; prev=${n:-0}
  BUILD_ONLY=1 RECORD_MB=600 lim 900 bash aot/ios/game.sh > build/pg-build-old.log 2>&1 || { echo "build failed"; exit 1; }
  lim 700 ios-deploy --id $PHONE --no-wifi --app_deltas $O/deltas-$PHONE --bundle $O/PcApp.app > build/pg-dl/i6.log 2>&1 || { echo "install failed"; exit 1; }
done; exit 4
