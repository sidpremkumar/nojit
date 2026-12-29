#!/bin/bash
# Presses a point in the game on the phone and takes a picture. usage: tap.sh x y picture.png   (1280x720 points)
# "tap.sh key:87 3000 picture.png" holds a Windows key (87 = W) for 3000 ms instead.
# PHONE and APP_ID as for game.sh. x of "-" only takes the picture.
cd "$(dirname "$0")/../.."; source local.env; U=${PHONE:-$DEVICE_UDID}; ID=${APP_ID:-${TEST_APP_ID:-com.example.aottest}}
if [ "$1" != - ]; then
  T=$(mktemp); echo "${1/key:/key } $2" > $T
  perl -e 'alarm shift; exec @ARGV' 20 ios-deploy --id $U --no-wifi --bundle_id $ID --upload $T --to Documents/tap.txt > /dev/null 2>&1 || echo "tap not sent"
  rm -f $T; sleep ${WAIT:-3}
fi
perl -e 'alarm shift; exec @ARGV' 25 xcrun devicectl device capture screenshot --device $U --destination "$3" > /dev/null 2>&1 || echo "no picture"
# The screen checks (games/<id>/screen.py) were written against a 1320 x 2868 phone picture with the game at the top.
# A phone with another screen size gets its game picture (full width, 16:9, 60 points down) put into that shape.
[ -f "$3" ] && python3 - "$3" <<'P'
import sys
from PIL import Image
i = Image.open(sys.argv[1]); w, h = i.size
if (w, h) != (1320, 2868) and h > w:
    s = 3 if w > 1000 else 2; t = (160 if w * 1.6 > h else 60) * s      # as GameScreen places it (aot/ios/gfx_app.mm)
    if w * 1.6 > h: w = round(w * 0.9886)      # measured on the unfolded Duo: the picture is 1382 of 1398 pixels wide
    g = i.crop((0, t, w, t + w * 9 // 16)).resize((1320, 742))
    o = Image.new('RGB', (1320, 2868)); o.paste(g, (0, 180)); o.save(sys.argv[1])
P
