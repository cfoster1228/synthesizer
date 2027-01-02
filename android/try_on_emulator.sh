#!/bin/bash
# Start a virtual Android phone (the size of a Pixel 10), install the app, run
# its self-test and take pictures. Used by .github/workflows/android.yml.
#   android/try_on_emulator.sh <folder with the apk files> <output folder>
set -u
APKS=$1; OUT=$2; API=${API:-34}
PKG=${PKG:-io.github.cfoster1228.sprocket}
IMAGE="system-images;android-$API;default;x86_64"    # plain Android: Google's services swamp a small machine
export PATH="$ANDROID_HOME/cmdline-tools/latest/bin:$ANDROID_HOME/emulator:$ANDROID_HOME/platform-tools:$PATH"
export ANDROID_AVD_HOME="$HOME/.android/avd"
mkdir -p "$OUT" "$ANDROID_AVD_HOME"
say() { echo "[$SECONDS s] $*"; }
fail() { say "STOP: $*"; echo "--- emulator"; tail -40 "$OUT/emulator.txt"; exit 1; }

echo 'KERNEL=="kvm", GROUP="kvm", MODE="0666", OPTIONS+="static_node=kvm"' | sudo tee /etc/udev/rules.d/99-kvm4all.rules > /dev/null
sudo udevadm control --reload-rules; sudo udevadm trigger --name-match=kvm; sudo chmod 666 /dev/kvm
df -h / | tail -1
yes | timeout 300 sdkmanager --install platform-tools emulator "$IMAGE" > /tmp/sdkmanager.txt 2>&1 || tail -c 600 /tmp/sdkmanager.txt
say "phone image ready"
echo no | avdmanager create avd -n phone -k "$IMAGE" -d pixel_6 --force 2>&1 | tail -1
AVD="$ANDROID_AVD_HOME/phone.avd/config.ini"; ls -la "$AVD"
# 1080 x 2424 at 420 dpi, like a Pixel 10
sed -i -E '/^(hw.lcd|disk.dataPartition|hw.ramSize|hw.cpu.ncore|hw.audio|hw.keyboard)/d' "$AVD"
printf 'hw.lcd.width=1080\nhw.lcd.height=2424\nhw.lcd.density=420\ndisk.dataPartition.size=3G\nhw.ramSize=3072\nhw.cpu.ncore=2\nhw.audioInput=yes\nhw.audioOutput=yes\nhw.keyboard=no\n' >> "$AVD"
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
sleep 10
adb shell settings put global window_animation_scale 0
adb shell settings put global transition_animation_scale 0
adb shell settings put global hide_error_dialogs 1      # "System UI isn't responding" would cover everything
adb shell settings put secure immersive_mode_confirmations confirmed    # "Viewing full screen, got it?"
# A virtual phone says it has a real keyboard, and then the one on the screen
# never comes up. This kind of image lets us unplug it.
adb root > /dev/null 2>&1; sleep 3; adb wait-for-device
adb shell 'for e in /sys/class/input/event*; do n=$(cat $e/device/name); case "$n" in *eyboard*|*qwerty*) echo "unplugging $n"; rm /dev/input/$(basename $e);; esac; done'
adb unroot > /dev/null 2>&1; sleep 3; adb wait-for-device
say "keyboard: $(adb shell am get-config | grep -oE 'nokeys|qwerty|12key' | head -1)"
# a camera hole in the middle of the short edge, like a Pixel's
adb shell cmd overlay enable com.android.internal.display.cutout.emulation.hole
# the whole system reloads after that, and restarts any window that opens meanwhile
for i in $(seq 1 18); do
  sleep 5; LOAD=$(adb shell cat /proc/loadavg | cut -d. -f1)
  [ "$i" -gt 3 ] && [ "${LOAD:-99}" -lt 4 ] && break
done
say "calm after $((i * 5)) s (load $LOAD)"

wait_for_exit() {   # <seconds>: until the app closes itself
  for i in $(seq 1 "$1"); do [ -z "$(adb shell pidof $PKG | tr -d '\r')" ] && return 0; sleep 1; done; return 1
}
said() { adb logcat -d | grep -E " godot *:|Godot|AndroidRuntime|FATAL|libsprocket|AAudio.*(open|Open)" | sed -E 's/^[0-9-]+ //' | cut -c1-300; }

waiting_for() {     # <seconds> <words>: until the app has said them
  for i in $(seq 1 "$1"); do adb logcat -d -s godot Godot | grep -q "$2" && return 0; sleep 1; done; say "never saw: $2"; return 1
}
open_app() {        # start it, and once more if Android threw it out while starting
  for try in 1 2; do
    adb logcat -c
    adb shell monkey -p $PKG --pct-syskeys 0 -c android.intent.category.LAUNCHER 1 > /dev/null 2>&1
    waiting_for 75 "OnGodotMainLoopStarted" && return 0
  done; return 1
}
tap_text() {        # press the button that has these words on it
  adb shell uiautomator dump /sdcard/u.xml > /dev/null 2>&1
  local b; b=$(adb shell cat /sdcard/u.xml | tr '>' '\n' | grep -m1 -iE "text=\"($1)\"" | grep -oE 'bounds="\[[0-9]+,[0-9]+\]\[[0-9]+,[0-9]+\]"' | grep -oE '[0-9]+' | tr '\n' ' ')
  if [ -z "$b" ]; then say "no button \"$1\" on the screen"; return 1; fi
  set -- $b; adb shell input tap $((($1 + $3) / 2)) $((($2 + $4) / 2)); say "pressed it at $((($1 + $3) / 2)) $((($2 + $4) / 2))"
}

pick_file() {       # a file in the phone's file picker, which may still be turning upright, with the name below the edge
  for i in 1 2 3 4 5 6; do
    tap_text "$1" && return 0
    [ "$i" -gt 2 ] && adb shell input swipe 500 900 500 500 400
    sleep 3
  done; return 1
}

say "=== self-test"
adb install -r "$APKS/sprocket-selftest.apk" 2>&1 | tail -1
open_app || fail "the app does not start"
window() {          # <name>: wait for the app to show this window, take its picture
  waiting_for "${2:-60}" "NOW SHOWING $1" || return 1
  sleep 3; adb exec-out screencap -p > "$OUT/window_$1.png"
}
if window permission 480; then
  tap_text "While using the app|Allow|Only this time"
  waiting_for 60 "NOW SHOWING editor" && sleep 2 && adb shell input tap 1200 800
  window keyboard
  # put the project it has just packed where a person would have received one
  adb shell "run-as $PKG cat files/exports/tour-test.sprocket" > /tmp/received.sprocket
  adb push /tmp/received.sprocket /sdcard/Download/received.sprocket | tail -1
  window share && adb shell input keyevent KEYCODE_BACK
  window picker && { pick_file "received.sprocket" || { adb exec-out screencap -p > "$OUT/window_picker2.png"; for i in 1 2 3; do adb shell input keyevent KEYCODE_BACK; done; }; }
  window save && for i in 1 2 3; do tap_text "Save" && break; sleep 3; done
fi
if wait_for_exit 60; then say "self-test finished"; else
  say "PROBLEM: the self-test did not finish"
  adb exec-out screencap -p > "$OUT/selftest_stuck.png"
  # is the app busy, or waiting for something?
  adb shell top -H -b -n 1 -p "$(adb shell pidof $PKG | tr -d '\r')" | head -25
fi
adb logcat -d > "$OUT/selftest_log.txt"
grep -q "SELFTEST finished with 0 problems" "$OUT/selftest_log.txt" && echo passed > "$OUT/verdict.txt" || echo "not passed" > "$OUT/verdict.txt"
said | tail -90
mkdir -p "$OUT/shots"
adb shell "run-as $PKG sh -c 'cd files && tar c selftest 2>/dev/null'" > "$OUT/shots.tar" && tar xf "$OUT/shots.tar" -C "$OUT/shots" 2>/dev/null; rm -f "$OUT/shots.tar"
ls "$OUT/shots" "$OUT/shots/selftest" 2>/dev/null | head -60
adb shell find /sdcard -name "saved-by-sprocket*" 2>/dev/null | head -3
adb uninstall $PKG | tail -1

say "=== the real app (the same as sprocket.apk, but for this computer's kind of processor)"
adb install -r "$APKS/sprocket-try.apk" 2>&1 | tail -1
open_app || fail "the app does not start"
sleep 8
adb exec-out screencap -p > "$OUT/app_start.png"
adb shell dumpsys activity activities | grep -E "topResumedActivity" | head -2
say "first minutes of a new player: start the first lesson, play middle C, look through the list"
adb shell input tap 2232 682; sleep 5                   # Start
adb exec-out screencap -p > "$OUT/app_lesson.png"
adb shell input tap 2015 138; sleep 4                   # NEXT
adb shell input swipe 412 1000 412 1000 600; sleep 1    # middle C, held a little
adb exec-out screencap -p > "$OUT/app_played.png"
adb shell input tap 2307 993; sleep 4                   # MENU
adb shell input swipe 1400 900 1400 300 500; sleep 3
adb exec-out screencap -p > "$OUT/app_scrolled.png"
adb shell input keyevent KEYCODE_BACK; sleep 3          # closes the menu
adb exec-out screencap -p > "$OUT/app_after_back.png"
say "closing and coming back"
adb shell input keyevent KEYCODE_HOME; sleep 3
adb shell monkey -p $PKG --pct-syskeys 0 -c android.intent.category.LAUNCHER 1 > /dev/null 2>&1; sleep 12
adb exec-out screencap -p > "$OUT/app_back.png"
say "leaving by the back gesture: two for the lesson, two more for the app"
adb shell input keyevent KEYCODE_BACK; sleep 1; adb shell input keyevent KEYCODE_BACK; sleep 4
adb exec-out screencap -p > "$OUT/app_left_lesson.png"
[ -n "$(adb shell pidof $PKG | tr -d '\r')" ] && say "the app is still there" || say "PROBLEM: that closed the app"
adb shell input keyevent KEYCODE_BACK; sleep 1; adb shell input keyevent KEYCODE_BACK
wait_for_exit 10 && say "and now it has closed" || say "PROBLEM: the app does not close"
adb logcat -d > "$OUT/app_log.txt"
said | tail -40
adb emu kill > /dev/null 2>&1; sleep 2; kill $EMU 2>/dev/null
say "done"
