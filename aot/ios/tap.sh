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
