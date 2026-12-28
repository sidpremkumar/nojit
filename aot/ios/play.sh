#!/bin/bash
# Starts the installed game on the phone and goes to the world list, with nobody at the phone.
# usage: PHONE=... APP_ID=... play.sh      pictures and the log go to build/pg-dl
cd "$(dirname "$0")/../.."; source local.env; export PHONE=${PHONE:-$DEVICE_UDID} APP_ID=${APP_ID:-${TEST_APP_ID:-com.example.aottest}}; D=build/pg-dl; mkdir -p $D
EXE='C:\Program Files (x86)\Steam\steamapps\common\Palworld\Pal\Binaries\Win64\Palworld-Win64-Shipping.exe'
log() { rm -rf $D/u; mkdir $D/u; perl -e 'alarm shift; exec @ARGV' 25 ios-deploy --id $PHONE --no-wifi --bundle_id $APP_ID --download=/Documents/wine-log.txt --to $D/u > /dev/null 2>&1; }
L=$D/u/Documents/wine-log.txt
for n in 1 2 3 4 5; do   # iOS sometimes puts something on an address the game needs: start over
  perl -e 'alarm shift; exec @ARGV' 40 xcrun devicectl device process launch --terminate-existing ${ENV:+--environment-variables "$ENV"} --device $PHONE $APP_ID "$EXE" > /dev/null 2>&1 || { echo "launch failed"; exit 1; }
  T=$SECONDS; sleep 4; log; grep -aqE "is taken|could not be mapped" $L || break; echo "address clash, again"
done
# what <picture>: which screen this is, from a few points of the 1320 pixel wide picture
what() { python3 - $1 <<'P'
import sys
from PIL import Image
i = Image.open(sys.argv[1]).convert('RGB').crop((0, 180, 1320, 922))
g = i.convert('L'); hi = lambda *b: g.crop(b).getextrema()[1]
red = lambda x, y: (lambda p: p[0] > 90 and p[0] > 2 * p[1])(i.getpixel((x, y)))
if hi(0, 10, 1320, 190) < 60 and hi(590, 465, 735, 500) > 120 and hi(400, 290, 920, 370) > 150: print('message')
elif red(1167, 68): print('news')
elif red(1105, 142) or red(1103, 126): print('worlds')
elif g.crop((360, 130, 960, 230)).resize((1, 1)).getpixel((0, 0)) > 150 and hi(0, 0, 1320, 742) - g.getextrema()[0] > 60: print('menu')
else: print('other')
P
}
# The home screen can look like the menu, so ask the phone whether the game is still open.
running() { perl -e 'alarm shift; exec @ARGV' 15 xcrun devicectl device info processes --device $PHONE > $D/procs.txt 2>/dev/null || return 0; grep -q "/AotTest" $D/procs.txt; }
while [ $((SECONDS - T)) -lt ${LIMIT:-240} ]; do
  running || { echo "$((SECONDS - T))s: the game has closed"; break; }
  [ $((++looks % 8)) != 0 ] || { log; grep -aq "exited with" $L && break; }
  bash aot/ios/tap.sh - - $D/now.png; w=$(what $D/now.png); [ "$w" = "$last" ] || echo "$((SECONDS - T))s: $w"; last=$w
  case $w in message) p="639 477";; news) p="640 625";; menu) p="640 412";; worlds) exit 0;; *) sleep 2; continue;; esac
  WAIT=2 bash aot/ios/tap.sh $p $D/now.png
done
log; grep -a -E "\[aot\] stopped|exited with" $L | cut -c1-140; echo "did not reach the world list"; exit 1
