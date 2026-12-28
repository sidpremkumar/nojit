#!/bin/bash
# Quick rebuild of only the phone half's Metal file (winemetal_unix.c), then the app. No Windows library changes, so nothing has to be re-translated.
cd "$(dirname "$0")/../.."; source local.env; D=vendor/madeira-src/dxmt; X=$D/src; mkdir -p build/dxmt/one
xcrun -sdk iphoneos clang -arch arm64 -miphoneos-version-min=18.0 -fblocks -O2 -w -x objective-c -I$D/include -I$D/libs -I$X/winemetal -I$X/airconv -c $X/winemetal/unix/winemetal_unix.c -o build/dxmt/one/winemetal_unix.o || exit 1
xcrun -sdk iphoneos ar r vendor/madeira-src/app/libdxmt_unix.a build/dxmt/one/winemetal_unix.o && cp vendor/madeira-src/app/libdxmt_unix.a build/dxmt/out/ || exit 1
BUILD_ONLY=1 APP_ID=${APP_ID:-${BUNDLE_ID:-com.example.madeira}} RECORD_MB=600 bash aot/ios/game.sh > build/pg-build-one.log 2>&1; tail -1 build/pg-build-one.log; grep -q "built and signed" build/pg-build-one.log
