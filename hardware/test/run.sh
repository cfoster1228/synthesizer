#!/bin/sh
# Runs both sketches on a pretend ESP32 against a real Sprocket, without
# windows or sound. Needs g++ and godot4 (GODOT=... for another name).
set -e
cd "$(dirname "$0")/../.."
OUT=$(mktemp -d)
for s in knob_box fruit_keys; do
  # secrets.h of the test folder comes first, whatever is next to the sketch
  sed 's/#include "secrets.h"/#include <secrets.h>/' "hardware/$s/$s.ino" > "$OUT/$s.cpp"
  g++ -std=c++17 -Wall -I hardware/test -include Arduino.h "$OUT/$s.cpp" hardware/test/main.cpp -o "$OUT/$s"
done
"${GODOT:-godot4}" --headless --audio-driver Dummy --path . -- "--tour=$OUT/shots:hardware" > "$OUT/log" 2>&1 &
APP=$!
sleep 3
"$OUT/knob_box" 7 & "$OUT/fruit_keys" 7 &
wait $APP || true
grep "pass\|FAIL\|SCRIPT\|TOUR\|heard" "$OUT/log"
rm -rf "$OUT"
