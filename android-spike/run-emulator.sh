#!/bin/bash
# Boots the arm64 emulator (headless), installs each APK given, launches it, waits for "DONE" in logcat, pulls
# results.txt and android-output.txt into $BUILD_OUT/results/<name>/, and shuts the emulator down again.
# Usage: run-emulator.sh <name>=<apk> [<name>=<apk> ...]
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
source "$HERE/env.sh"
ADB="$ANDROID_HOME/platform-tools/adb"
PKG=com.gileskayo.seal.spike
AVD=seal-spike-362
mkdir -p "$BUILD_OUT/results"
"$ANDROID_HOME/emulator/emulator" -avd "$AVD" -no-window -no-audio -no-boot-anim -no-snapshot \
  > "$BUILD_OUT/results/emulator.log" 2>&1 &
EMU=$!
trap '"$ADB" emu kill >/dev/null 2>&1 || true; sleep 3; kill $EMU 2>/dev/null || true' EXIT
boot=$(date +%s)
until "$ADB" devices | grep -q "emulator-.*device$"; do
  kill -0 "$EMU" 2>/dev/null || { echo "emulator exited:"; tail -5 "$BUILD_OUT/results/emulator.log"; exit 1; }
  sleep 3
done
until [ "$("$ADB" shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = "1" ]; do sleep 3; done
echo "emulator booted in $(( $(date +%s) - boot ))s; ro.debuggable=$("$ADB" shell getprop ro.debuggable | tr -d '\r') build=$("$ADB" shell getprop ro.build.type | tr -d '\r')"
for pair in "$@"; do
  name=${pair%%=*}; apk=${pair#*=}
  out="$BUILD_OUT/results/$name"; rm -rf "$out"; mkdir -p "$out"
  "$ADB" uninstall "$PKG" >/dev/null 2>&1 || true
  # A reinstall can't write into the external files dir an earlier install left behind (EACCES): clear it.
  "$ADB" shell rm -rf "/sdcard/Android/data/$PKG" >/dev/null 2>&1 || true
  "$ADB" install "$apk" >/dev/null
  "$ADB" logcat -c
  "$ADB" shell am start -W -n "$PKG/.MainActivity" | grep -E 'TotalTime|Status' || true
  for _ in $(seq 1 120); do
    "$ADB" logcat -d -s SealSpike:I AndroidRuntime:E | grep -qE 'SealSpike.*DONE|FATAL EXCEPTION' && break
    "$ADB" shell pidof "$PKG" >/dev/null 2>&1 || { sleep 2; break; }   # the app died without a Java exception
    sleep 2
  done
  "$ADB" logcat -d > "$out/logcat.txt"
  "$ADB" pull "/sdcard/Android/data/$PKG/files/results.txt" "$out/" >/dev/null 2>&1 || echo "no results.txt"
  "$ADB" pull "/sdcard/Android/data/$PKG/files/android-output.txt" "$out/" >/dev/null 2>&1 || echo "no android-output.txt"
  grep -E 'CheckJNI|JNI DETECTED|FATAL|Abort' "$out/logcat.txt" | head -5 || true
  echo "== $name"; cat "$out/results.txt" 2>/dev/null || grep -E 'SealSpike|AndroidRuntime' "$out/logcat.txt" | tail -20
  if [ -f "$out/android-output.txt" ]; then
    cmp -s "$out/android-output.txt" "$HERE/fixtures/mac-output.txt" && echo "MATCHES Mac output byte for byte" \
      || { echo "DIFFERS from Mac output:"; diff "$HERE/fixtures/mac-output.txt" "$out/android-output.txt" > "$out/diff.txt" || true; head -20 "$out/diff.txt"; }
  fi
done
