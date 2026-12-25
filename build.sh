#!/bin/sh
# Build build/vi.com with sjasmplus (tools/ copy, else PATH)
set -e
cd "$(dirname "$0")"
ROOT=$(pwd)
SJ="$ROOT/tools/sjasmplus-1.24.0.win/sjasmplus.exe"
[ -x "$SJ" ] || SJ=sjasmplus
mkdir -p build
cd src
"$SJ" --nologo --msg=war --lst=../build/vi.lst --sym=../build/vi.sym main.asm
cd ..
ls -l build/vi.com
# test program for vfont.asm (tests/run_tests.py, vfont_*)
cd tests
"$SJ" --nologo --msg=war --sym=../build/vftest.sym vftest.asm
cd ..
ls -l build/vftest.com
# diagnostic for a real HAL NOTE (tests/hndump.asm, run by hand and by the test hndump_halnote)
cd tests
"$SJ" --nologo --msg=war --sym=../build/hndump.sym hndump.asm
cd ..
ls -l build/hndump.com
