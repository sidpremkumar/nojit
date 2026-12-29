#!/bin/bash
# One repeatable speed test: my test world, the same walk, the same length of measuring.
#   PHONE=<udid> APP_ID=<id> [GAME=<id>] [WORLD=crowd|normal] [WALK=ms] [SECS=60] [COOL=180] bench.sh name High|Low ["sg.X=1 r.Y=0"]
# WORLD puts build/save/<WORLD>.sav in as the world's rules (aot/save/setopt.py makes them). Adds a line to docs/bench.tsv.
set -u; : ${WORLD:=normal}; cd "$(dirname "$0")/../.."; N=$1; O=build/pg-dl/look
source aot/game.sh.inc || exit 1; W=$TEST_WORLD      # the test world's folder name: games/<id>/test.env
lim(){ perl -e 'alarm shift; exec @ARGV' "$@"; }
# The game saves where the character stands, so a walk would move the start of every later test: put the same saved spot back first.
#   build/save/start holds it (Level, LevelMeta and the player file of my own test world); START=0 leaves the world as it is,
#   SPOT=near|far starts from build/save/near or far instead (made with aot/save/spot.py).
lim 30 xcrun devicectl device process launch --terminate-existing --device $PHONE $APP_ID trim >/dev/null 2>&1; sleep 2
Q="ios-deploy --id $PHONE --no-wifi --bundle_id $APP_ID"
D=$(lim 40 $Q --list=/Documents/prefix/drive_c/users/mobile/$SAVEGAME_DIR 2>/dev/null | grep "$W/WorldOption.sav\|$W/Level.sav" | grep -v /backup/ | head -1); D=${D%/*}
[ "$D" ] || { echo "$N: test world not found"; exit 1; }
put(){ # local file, name in the world; checked by reading it back
  local T; lim 30 $Q --upload "$1" --to "${D#/}/$2" >/dev/null 2>&1; T=$(mktemp -d); lim 30 $Q --download="$D/$2" --to $T >/dev/null 2>&1; cmp -s "$1" "$T$D/$2"
}
if [ "${START:-1}" != 0 ]; then
  for f in $(cd build/save/${SPOT:=start} && find . -name '*.sav' | sed 's|^\./||'); do put build/save/$SPOT/$f $f || { echo "$N: the starting spot did not arrive"; exit 1; }; done
fi
if [ "${WORLD:-}" ]; then put build/save/$WORLD.sav WorldOption.sav || { echo "$N: world rules did not arrive"; exit 1; }; fi
# Never test on a hot phone: it hurts the phone, and iOS slows everything down. Wait until iOS says it is cool (HEAT=warm: or warm), at most
# an hour, and look every two minutes with the game closed. Whatever happens, the game is closed when this script ends.
trap 'lim 30 xcrun devicectl device process launch --terminate-existing --device $PHONE $APP_ID heat >/dev/null 2>&1' EXIT; trap 'exit 1' ALRM TERM
heat(){ local T; T=$(mktemp -d); lim 30 xcrun devicectl device process launch --terminate-existing --device $PHONE $APP_ID heat >/dev/null 2>&1; sleep 2
  lim 30 $Q --download=/Documents/heat.txt --to $T >/dev/null 2>&1; cut -d, -f1 $T/Documents/heat.txt 2>/dev/null; }
t0=$(date +%s)
while :; do h=$(heat); case "$h/${HEAT:-cool}" in cool/*|warm/warm) break;; esac
  [ $(($(date +%s) - t0)) -lt 3600 ] || { echo "$N: not started, the phone is still ${h:-not answering} after an hour"; exit 1; }; sleep 120; done
echo "$N: phone is $h after $((($(date +%s) - t0) / 60)) min of rest, $(date +%T)"
# The phone slows down as it warms up (17.8 fps fell to 14.5 over seven minutes), so every test starts after the same rest.
if [ "${COOL:=180}" != 0 ]; then
  lim 30 xcrun devicectl device process launch --terminate-existing --device $PHONE $APP_ID trim >/dev/null 2>&1; sleep $COOL
fi
# a start can fail for reasons of its own (the multiplayer login losing its connection puts a box in the way): try once more
bash aot/ios/look.sh "$@" || { echo "$N: starting again"; bash aot/ios/look.sh "$@" || exit 1; }
export PHONE APP_ID
[ "${WALK:-0}" = 0 ] || WAIT=1 bash aot/ios/tap.sh key:87 $WALK $O/$N.walk.png
# MOVES="68:4000 87:5000": more steps, each a Windows key (87 forward, 68 right, 65 left, 83 back) and how many ms; a picture after each (SHOT=mid: while it moves);
#   look:400 turns the camera, hit:30 taps Hit 30 times. In-between frames are on in the app: ENV='{"MADEIRA_FRAMEGEN":"0"}' measures without them.
i=0; for m in ${MOVES:-}; do i=$((i + 1)); case $m in look:*) WAIT=2 bash aot/ios/tap.sh "move ${m#*:}" 0 $O/$N.m$i.png; continue;; hit:*) WAIT=$((${m#*:} / 4 + 2)) bash aot/ios/tap.sh "hit ${m#*:}" 0 $O/$N.m$i.png; continue;; esac; WAIT=$([ "${SHOT:-}" = mid ] && echo 2 || echo $((${m#*:} / 1000 + 2))) bash aot/ios/tap.sh key:${m%:*} ${m#*:} $O/$N.m$i.png; done
sleep $((${WALK:-0} / 1000 + ${SECS:-60})); bash build/pg-dl/follow.sh 1 0 > /dev/null 2>&1; cp ${WORK:-build/pg-dl}/nowc.png $O/$N.png; cp ${WORK:-build/pg-dl}/u/Documents/wine-log.txt $O/$N.log
python3 - $O/$N.log "$N" "${WORLD:-normal}" "$2" "${3:-}" "${SECS:-60}" <<'P'
import sys,re,time
f,n,w,lv,st,secs=sys.argv[1:]; b=open(f,'rb').read()
if b'Windows process exited' in b: print(n+': the game stopped (%s), no speed'%(b'reached code without a translation' if b'exited with 2567' in b else b'see the log').decode()); sys.exit(4)
# frame counter with the phone's clock: exact, and not mixed with loading as the 64-frame averages are
P=[(int(a),float(t)) for a,t in re.findall(rb'Present #(\d+) t=([\d.]+)',b)]; e=P[-1][1]; P=[p for p in P if p[1]>=e-float(secs)]
ft=sorted((b[1]-a[1])/(b[0]-a[0])*1000 for a,b in zip(P,P[1:])); fps=(P[-1][0]-P[0][0])/(P[-1][1]-P[0][1])
mem=[int(x) for x in re.findall(rb'fpMB=(\d+)',b)][-1]; slow=len(re.findall(rb'iOS keeps the fast cores back',b))
r='%s\t%s\t%s\t%s %s\t%.1f\t%.1f\t%d\t%d'%(time.strftime('%F %H:%M'),n,w,lv,st,fps,1000/ft[int(len(ft)*.95)],mem,slow)
new=not __import__('os').path.exists('docs/bench.tsv')
with open('docs/bench.tsv','a') as o:
    if new: o.write('when\ttest\tworld\tsettings\tfps\tslowest 5% fps\tmemory MB\tslowed by iOS\n')
    o.write(r+'\n')
print(r)
P
