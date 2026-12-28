#!/bin/bash
# Start a virtual Android phone, install the app, run it and take pictures.
# Used by .github/workflows/android.yml; needs ANDROID_HOME and /dev/kvm.
#   android/try_on_emulator.sh <app.apk> <output folder> [device] [android level]
set -u
APK=$1; OUT=$2; DEVICE=${3:-pixel_6}; API=${4:-34}
PKG=io.github.cfoster1228.sprocket
IMAGE="system-images;android-$API;google_apis;x86_64"
export PATH="$ANDROID_HOME/cmdline-tools/latest/bin:$ANDROID_HOME/emulator:$ANDROID_HOME/platform-tools:$PATH"
mkdir -p "$OUT"
sudo chmod 666 /dev/kvm
yes | sdkmanager --install emulator "$IMAGE" > "$OUT/sdkmanager.txt" 2>&1
echo no | avdmanager create avd -n phone -k "$IMAGE" -d "$DEVICE" --force 2>&1 | tail -2
emulator -avd phone -no-window -no-boot-anim -no-snapshot -gpu swiftshader_indirect -memory 3072 -cores 2 > "$OUT/emulator.txt" 2>&1 &
adb wait-for-device
for i in $(seq 1 120); do
  [ "$(adb shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = 1 ] && break
  sleep 2
done
echo "phone started after ${SECONDS}s"
adb shell settings put system accelerometer_rotation 0
adb install -r "$APK" 2>&1 | tail -2
adb logcat -c
adb shell monkey -p "$PKG" -c android.intent.category.LAUNCHER 1 2>&1 | tail -1
sleep 25
adb exec-out screencap -p > "$OUT/01_start.png"
adb logcat -d > "$OUT/logcat.txt"
adb shell dumpsys activity activities | grep -E "mResumedActivity|topResumedActivity" | head -3
echo "--- what the app said"
grep -E "godot|Godot" "$OUT/logcat.txt" | tail -60
adb emu kill > /dev/null 2>&1
