#!/bin/zsh
# Convert the graphics DLL set and check it on this Mac.
set -e
cd "${0:a:h}/.."
mad=vendor/madeira-src
python3 aot/dll_convert.py $PWD/$mad/toolchains/llvm-mingw-*-universal/bin/llvm-objdump \
  $mad/app/Madeira/aarch64-windows build/dll d3d11.dll dxgi.dll
clang -O2 -Iaot -Ibuild/dll aot/dll_load.c aot/dll_sys.c aot/dll_test.c aot/dll_main.c build/dll/blobs.S -o build/dll/dll-test
python3 aot/guard.py 60 build/dll/dll-test
