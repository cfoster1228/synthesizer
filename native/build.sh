#!/bin/bash
# Builds Sprocket's sound engine.
#
#   native/build.sh linux          for this computer (needs clang or gcc)
#   native/build.sh windows mac    from any computer (needs: pip install ziglang)
#   native/build.sh android        needs the Android NDK; set ANDROID_NDK_HOME
#   native/build.sh test           build and run the checks
#   native/build.sh check-memory   the same checks with memory checking (gcc)
#
# The results land in addons/sprocket_engine/ and are part of the project, so
# nobody needs to run this unless they change the C code.
set -e
cd "$(dirname "$0")"
OUT=../addons/sprocket_engine
SRC="src/engine.c src/synth.c src/voices.c src/drums.c src/drumkinds.c src/effects.c src/fam.c src/fam_view.c src/rack.c src/rack2.c src/wall.c src/port.c src/resample.c src/out_android.c amo/fm-kick/dsp.c"
GODOT="src/godot.c"
FLAGS="-std=gnu11 -O2 -ffp-contract=off -fvisibility=hidden -Wall -Wno-unused-function -Wno-unused-variable -Wno-unused-const-variable -Iamo/include -Ishim"
ZIG="python3 -m ziglang cc"
mkdir -p "$OUT" build

for what in "$@"; do
  echo "== $what"
  case $what in
    linux)
      ${CC:-clang} $FLAGS -fPIC -shared $SRC $GODOT -lm -lpthread -Wl,--gc-sections -s -o "$OUT/libsprocket.linux.x86_64.so" ;;
    linux-portable)   # works on older systems too (glibc 2.28, 2018)
      $ZIG -target x86_64-linux-gnu.2.28 $FLAGS -fPIC -shared $SRC $GODOT -lm -lpthread -s -o "$OUT/libsprocket.linux.x86_64.so"
      $ZIG -target aarch64-linux-gnu.2.28 $FLAGS -fPIC -shared $SRC $GODOT -lm -lpthread -s -o "$OUT/libsprocket.linux.arm64.so" ;;
    windows)
      $ZIG -target x86_64-windows-gnu $FLAGS -shared $SRC $GODOT -s -o "$OUT/sprocket.windows.x86_64.dll"
      rm -f "$OUT"/*.pdb "$OUT"/*.lib ;;
    mac)
      $ZIG -target x86_64-macos.11.0 $FLAGS -fPIC -shared $SRC $GODOT -o "$OUT/libsprocket.macos.x86_64.dylib"
      $ZIG -target aarch64-macos.11.0 $FLAGS -fPIC -shared $SRC $GODOT -o "$OUT/libsprocket.macos.arm64.dylib" ;;
    android)
      T=$(echo "$ANDROID_NDK_HOME"/toolchains/llvm/prebuilt/*/bin)
      for abi in aarch64:arm64 x86_64:x86_64; do
        "$T/${abi%%:*}-linux-android24-clang" $FLAGS -fPIC -shared $SRC $GODOT -lm -ldl \
          -Wl,-z,max-page-size=16384 -Wl,-z,common-page-size=16384 -Wl,--gc-sections -s \
          -o "$OUT/libsprocket.android.${abi##*:}.so"
      done ;;
    test)
      ${CC:-clang} $FLAGS -DSPROCKET_SPY $SRC test/check.c -lm -lpthread -o build/check && build/check ;;
    check-memory)
      gcc $FLAGS -w -DSPROCKET_SPY -g -O1 -fsanitize=address,undefined -fno-omit-frame-pointer $SRC test/check.c -lm -lpthread -o build/check_memory && build/check_memory ;;
    *) echo "unknown: $what"; exit 1 ;;
  esac
done
