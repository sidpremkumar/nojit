#!/bin/bash
# test.sh program.exe starts.bin   run both sides under guard.py and compare.
# Never run run-x64 directly on many cases: it once took the whole Mac down (kernel panic).
set -u; cd "$(dirname "$0")/../build/aot"
python3 ../../aot/guard.py 45 ./run-arm64 "$1" "$2" arm.res 4 12 && python3 ../../aot/ref.py "$1" "$2" arm.res x64.res 4 && ./compare "$2" arm.res x64.res
