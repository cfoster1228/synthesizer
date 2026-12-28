#!/bin/bash
# Start a virtual Android phone (the size of a Pixel 10), install the app, run
# its self-test and take pictures. Used by .github/workflows/android.yml.
#   android/try_on_emulator.sh <folder with the apk files> <output folder>
set -u
APKS=$1; OUT=$2; API=${API:-34}
PKG=io.github.cfoster1228.sprocket
IMAGE="system-images;android-$API;google_apis;x86_64"
export PATH="$ANDROID_HOME/cmdline-tools/latest/bin:$ANDROID_HOME/emulator:$ANDROID_HOME/platform-tools:$PATH"
mkdir -p "$OUT"
say() { echo "[$SECONDS s] $*"; }
fail() { say "STOP: $*"; echo "--- emulator"; tail -40 "$OUT/emulator.txt"; exit 1; }

echo 'KERNEL=="kvm", GROUP="kvm", MODE="0666", OPTIONS+="static_node=kvm"' | sudo tee /etc/udev/rules.d/99-kvm4all.rules > /dev/null
sudo udevadm control --reload-rules; sudo udevadm trigger --name-match=kvm; sudo chmod 666 /dev/kvm
df -h / | tail -1
yes | timeout 300 sdkmanager --install platform-tools emulator "$IMAGE" > "$OUT/sdkmanager.txt" 2>&1
tail -2 "$OUT/sdkmanager.txt"
say "phone image ready"
echo no | avdmanager create avd -n phone -k "$IMAGE" -d pixel_6 --force 2>&1 | tail -1
AVD=$(find ~ -path '*phone.avd/config.ini' 2>/dev/null | head -1)
# 1080 x 2424 at 420 dpi, like a Pixel 10
sed -i -E '/^(hw.lcd|disk.dataPartition|hw.ramSize|hw.cpu.ncore|hw.audio)/d' "$AVD"
printf 'hw.lcd.width=1080\nhw.lcd.height=2424\nhw.lcd.density=420\ndisk.dataPartition.size=3G\nhw.ramSize=3072\nhw.cpu.ncore=2\nhw.audioInput=yes\nhw.audioOutput=yes\n' >> "$AVD"
emulator -accel-check || true
emulator -avd phone -no-window -no-boot-anim -no-snapshot -noaudio -camera-back none -gpu swiftshader_indirect > "$OUT/emulator.txt" 2>&1 &
EMU=$!
for i in $(seq 1 110); do
  kill -0 $EMU 2>/dev/null || fail "the emulator quit"
  [ "$(timeout 5 adb shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = 1 ] && break
  [ "$i" = 110 ] && fail "the phone did not start in time"
  sleep 2
done
say "phone is up: Android $(adb shell getprop ro.build.version.release | tr -d '\r'), runs $(adb shell getprop ro.product.cpu.abilist | tr -d '\r')"
sleep 5
adb shell settings put global window_animation_scale 0

wait_for_exit() {   # <seconds>: until the app closes itself
  for i in $(seq 1 "$1"); do [ -z "$(adb shell pidof $PKG | tr -d '\r')" ] && return 0; sleep 1; done; return 1
}
said() { adb logcat -d | grep -E " godot *:|Godot|AndroidRuntime|FATAL|libsprocket|AAudio.*(open|Open)" | sed -E 's/^[0-9-]+ //' | cut -c1-300; }

say "=== self-test"
adb install -r "$APKS/sprocket-selftest.apk" 2>&1 | tail -1
adb shell pm grant $PKG android.permission.RECORD_AUDIO
adb logcat -c
adb shell monkey -p $PKG -c android.intent.category.LAUNCHER 1 > /dev/null 2>&1
sleep 6
adb exec-out screencap -p > "$OUT/selftest_start.png"
wait_for_exit 300 && say "self-test finished" || say "self-test still running after 5 minutes"
adb logcat -d > "$OUT/selftest_log.txt"
said | tail -90
mkdir -p "$OUT/shots"
adb shell "run-as $PKG sh -c 'cd files && tar c selftest 2>/dev/null'" > "$OUT/shots.tar" && tar xf "$OUT/shots.tar" -C "$OUT/shots" 2>/dev/null; rm -f "$OUT/shots.tar"
ls "$OUT/shots" "$OUT/shots/selftest" 2>/dev/null | head -60
adb uninstall $PKG | tail -1

say "=== the real app"
adb install -r "$APKS/sprocket.apk" 2>&1 | tail -1
adb logcat -c
adb shell monkey -p $PKG -c android.intent.category.LAUNCHER 1 2>&1 | tail -1
sleep 14
adb exec-out screencap -p > "$OUT/app_start.png"
adb shell dumpsys activity activities | grep -E "topResumedActivity" | head -2
say "closing and coming back"
adb shell input keyevent KEYCODE_HOME; sleep 3
adb shell monkey -p $PKG -c android.intent.category.LAUNCHER 1 > /dev/null 2>&1; sleep 5
adb exec-out screencap -p > "$OUT/app_back.png"
adb logcat -d > "$OUT/app_log.txt"
said | tail -40
adb emu kill > /dev/null 2>&1; sleep 2; kill $EMU 2>/dev/null
say "done"
