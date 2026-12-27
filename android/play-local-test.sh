#!/bin/bash
# Seal Speak (#437): Google Play's install → pack → captions path on an emulator, with nothing uploaded and no adb push
# of the pack. bundletool's --local-testing makes the Play Asset Delivery library read the packs bundletool put on the
# phone instead of asking Play (Android docs: "Packs fetch from external storage instead of Play", so a real network
# drop can't be shown here; the JVM tests cover that path). Steps:
#   play-local-test.sh fresh                  new seal-437 AVD (the iPhone 17's size, API 35), wiped, booted headless
#   play-local-test.sh install <aab> [tag]    bundletool build-apks --local-testing + install-apks (signed: throwaway key)
#   play-local-test.sh captions <dir>         open it, wait for the pack, caption a recorded clip, screenshot both
#   play-local-test.sh killed <dir>           (on-demand bundle) kill the app mid-download, open it again: it finishes
#   play-local-test.sh full <dir>             (on-demand bundle) storage full: says so; space freed + Try again: it works
#   play-local-test.sh offline <dir>          (on-demand bundle) no network: says so; network back + Try again: it works
#   play-local-test.sh corrupt <dir>          (on-demand bundle) one byte of the downloaded encoder changed: deleted, fetched again
#   play-local-test.sh kill                   shut the emulator down
# Results and logs land in $SEAL_ANDROID_ROOT/play-local/.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
source "$HERE/env.sh"
ADB="$ANDROID_HOME/platform-tools/adb"
PKG=com.gileskayo.captions
ACT=$PKG/com.gileskayo.seal.MainActivity
AVD=seal-437
PACK=speech_parakeet_v3_int8_v1
ROOT437="${SEAL_437_ROOT:-/Volumes/MARVIN-Cold/build-cache/android-437}"
OUT="$ROOT437/play-local"; mkdir -p "$OUT"
BUNDLETOOL="${BUNDLETOOL:-$ROOT437/tools/bundletool-all-1.18.3.jar}"
KS="${SEAL_TEST_KEYSTORE:-$ROOT437/keys/throwaway-upload.jks}"
KS_PASS="${SEAL_TEST_KEYSTORE_PASS_FILE:-$ROOT437/keys/throwaway.pass}"
EXT=/sdcard/Android/data/$PKG/files
log() { echo "$(date '+%H:%M:%S') $*"; }
bt() { "$JAVA_HOME/bin/java" -jar "$BUNDLETOOL" "$@"; }

wait_log() {   # wait_log <pattern> <timeout s>: the first matching line, or fail
  local end=$(( $(date +%s) + $2 )) line
  while [ "$(date +%s)" -lt "$end" ]; do
    line=$("$ADB" logcat -d -s SealSpeak:* AndroidRuntime:E 2>/dev/null | grep -E "$1" | head -1 || true)
    [ -n "$line" ] && { echo "$line"; return 0; }
    sleep 2
  done
  return 1
}
ui_dump() { "$ADB" shell uiautomator dump /sdcard/ui.xml >/dev/null 2>&1; "$ADB" shell cat /sdcard/ui.xml; }
on_screen() { ui_dump | grep -qE "(text|content-desc)=\"[^\"]*$1"; }
expect() { if on_screen "$1"; then log "  ok: \"$1\" on screen"; else log "  FAIL: \"$1\" not on screen"; ui_dump > "$2/ui-fail.xml"; exit 1; fi; }
tap_text() {
  local b; b=$(ui_dump | tr '>' '\n' | grep -E "(text|content-desc)=\"$1\"" | head -1 | sed -n 's/.*bounds="\[\([0-9]*\),\([0-9]*\)\]\[\([0-9]*\),\([0-9]*\)\]".*/\1 \2 \3 \4/p')
  [ -n "$b" ] || { echo "no view '$1' on screen"; return 1; }
  set -- $b; "$ADB" shell input tap $(( ($1 + $3) / 2 )) $(( ($2 + $4) / 2 ))
}
shot() { "$ADB" exec-out screencap -p > "$1"; log "  $1"; }
demo_bar() {
  "$ADB" shell settings put global sysui_demo_allowed 1
  "$ADB" shell am broadcast -a com.android.systemui.demo -e command enter >/dev/null
  "$ADB" shell am broadcast -a com.android.systemui.demo -e command clock -e hhmm 0941 >/dev/null
  "$ADB" shell am broadcast -a com.android.systemui.demo -e command battery -e level 100 -e plugged false >/dev/null
  "$ADB" shell am broadcast -a com.android.systemui.demo -e command notifications -e visible false >/dev/null
}
launch() { "$ADB" logcat -c; "$ADB" shell am start -n "$ACT" "$@" >/dev/null; }
pack_dir() {   # where Play put the downloaded pack (internal storage; the emulator image allows adb root)
  "$ADB" shell "find /data/data/$PKG/files/assetpacks -type d -name $PACK -path '*/assets/*' 2>/dev/null | head -1" | tr -d '\r'
}
free_mb() { "$ADB" shell df -k /data | tail -1 | awk '{print int($4 / 1024)}'; }
fixture() {   # the recorded clip the emulator plays in as the microphone (audio only, never the pack)
  "$ADB" shell mkdir -p $EXT/fixtures
  "$ADB" push "$SEAL_ANDROID_ROOT/fixtures/conversation-loop.pcm" $EXT/fixtures/ >/dev/null
}

case "${1:-}" in
fresh)
  "$ADB" devices | grep -q "emulator-.*device$" && { log "an emulator is already running: kill it first"; exit 1; }
  echo no | "$ANDROID_HOME/cmdline-tools/latest/bin/avdmanager" create avd -f -n "$AVD" \
    -k "system-images;android-35;google_apis;arm64-v8a" >/dev/null
  cfg="$ANDROID_AVD_HOME/$AVD.avd/config.ini"
  for kv in "hw.lcd.width=1206" "hw.lcd.height=2622" "hw.lcd.density=480" "hw.ramSize=4096" "hw.cpu.ncore=4" \
            "disk.dataPartition.size=6442450944" "hw.keyboard=yes" "hw.gpu.enabled=yes" "hw.gpu.mode=swiftshader_indirect"; do
    k=${kv%%=*}; grep -v "^$k *=" "$cfg" > "$cfg.tmp" || true; mv "$cfg.tmp" "$cfg"; echo "$k = ${kv#*=}" >> "$cfg"
  done
  nohup "$ANDROID_HOME/emulator/emulator" -avd "$AVD" -no-window -no-boot-anim -no-snapshot -no-audio -wipe-data \
    > "$OUT/emulator.log" 2>&1 &
  until "$ADB" devices | grep -q "emulator-.*device$"; do sleep 3; done
  until [ "$("$ADB" shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = "1" ]; do sleep 3; done
  "$ADB" shell settings put global window_animation_scale 0; "$ADB" shell settings put global transition_animation_scale 0
  "$ADB" shell settings put system screen_off_timeout 3600000; "$ADB" shell svc power stayon true
  log "fresh $AVD: $("$ADB" shell wm size | tr -d '\r' | tail -1), API $("$ADB" shell getprop ro.build.version.sdk | tr -d '\r'), /data free $(free_mb) MB"
  ;;
install)
  aab=${2:?aab}; tag=${3:-$(basename "$aab" .aab)}
  apks="$OUT/$tag.apks"; rm -f "$apks"
  bt build-apks --bundle="$aab" --output="$apks" --local-testing --ks="$KS" --ks-pass="file:$KS_PASS" --ks-key-alias=upload
  bt get-size total --apks="$apks" | tee "$OUT/$tag-size.csv"
  "$ADB" uninstall $PKG >/dev/null 2>&1 || true   # local testing doesn't do updates
  bt install-apks --apks="$apks" --adb="$ADB"
  "$ADB" shell pm grant $PKG android.permission.RECORD_AUDIO 2>/dev/null || true
  log "installed $tag; /data free $(free_mb) MB; packages: $("$ADB" shell pm path $PKG | tr -d '\r' | tr '\n' ' ')"
  log "local-testing files pushed: $("$ADB" shell ls $EXT/local_testing 2>/dev/null | grep -c apk || echo 0)"
  ;;
captions)
  dir=${2:?dir}; mkdir -p "$dir"; demo_bar; fixture
  "$ADB" shell am force-stop $PKG
  launch --es fixture conversation-loop.pcm --ed fixture_seconds 60 --ez autostart true
  sleep 3; shot "$dir/1-opened.png"
  wait_log "PACK_READY|PACK_STOPPED" 900 | tee "$dir/pack.log"
  grep -q PACK_READY "$dir/pack.log" || { shot "$dir/stopped.png"; exit 1; }
  wait_log "FIRST_CAPTION|start failed" 300 | tee -a "$dir/pack.log"
  "$ADB" shell dumpsys meminfo $PKG | grep -E "TOTAL PSS|TOTAL RSS" | head -2 | tee -a "$dir/pack.log"
  sleep 25; shot "$dir/2-captions.png"
  "$ADB" logcat -d -s SealSpeak:* > "$dir/logcat.txt"
  grep -q FIRST_CAPTION "$dir/pack.log" && log "ok: captions ran" || { log "FAIL: no captions"; exit 1; }
  ;;
killed)
  dir=${2:?dir}; mkdir -p "$dir"; demo_bar
  "$ADB" shell am force-stop $PKG
  launch
  wait_log "PACK_PROGRESS id=$PACK percent=(2[0-9]|[3-8][0-9])" 600 | tee "$dir/before-kill.log"
  shot "$dir/1-downloading.png"
  "$ADB" shell am force-stop $PKG; log "killed mid-download"
  sleep 2; launch
  wait_log "PACK_READY|PACK_STOPPED" 900 | tee "$dir/after.log"
  "$ADB" logcat -d -s SealSpeak:* > "$dir/logcat.txt"
  grep -q PACK_READY "$dir/after.log" && log "ok: finished after the kill" || { shot "$dir/stopped.png"; log "FAIL"; exit 1; }
  ;;
full)
  dir=${2:?dir}; mkdir -p "$dir"; demo_bar
  "$ADB" shell am force-stop $PKG
  free=$(free_mb); keep=600   # less than the 672 MB pack twice plus room: setup must say so before asking
  fill=$(( free - keep )); log "filling /data: $fill MB of $free MB free"
  "$ADB" shell "fallocate -l ${fill}M /data/local/tmp/fill 2>/dev/null || dd if=/dev/zero of=/data/local/tmp/fill bs=1048576 count=$fill 2>/dev/null"
  log "/data free now $(free_mb) MB"
  launch; wait_log "PACK_STOPPED" 300 | tee "$dir/full.log"
  sleep 2; expect "Not enough space for English" "$dir"; expect "Try again" "$dir"; shot "$dir/1-no-space.png"
  "$ADB" shell rm -f /data/local/tmp/fill; log "space freed: $(free_mb) MB"
  "$ADB" logcat -c; tap_text "Try again"; sleep 2; shot "$dir/2-after-try-again.png"
  wait_log "PACK_READY|PACK_STOPPED" 900 | tee "$dir/retry.log"
  grep -q PACK_READY "$dir/retry.log" && log "ok: works once there is room" || { log "FAIL"; exit 1; }
  ;;
offline)
  dir=${2:?dir}; mkdir -p "$dir"; demo_bar
  "$ADB" shell am force-stop $PKG
  "$ADB" shell svc wifi disable; "$ADB" shell svc data disable; sleep 3
  launch; wait_log "PACK_STOPPED" 120 | tee "$dir/offline.log"
  sleep 2; expect "Seal needs the internet once" "$dir"; shot "$dir/1-offline.png"
  "$ADB" shell svc wifi enable; "$ADB" shell svc data enable; sleep 8
  "$ADB" logcat -c; tap_text "Try again"
  wait_log "PACK_READY|PACK_STOPPED" 900 | tee "$dir/retry.log"
  grep -q PACK_READY "$dir/retry.log" && log "ok: works once online" || { log "FAIL"; exit 1; }
  ;;
corrupt)
  dir=${2:?dir}; mkdir -p "$dir"
  "$ADB" root >/dev/null; sleep 3
  p=$(pack_dir); [ -n "$p" ] || { log "no downloaded pack: run captions first"; exit 1; }
  f="$p/encoder.int8.onnx"; log "changing one byte of $f"
  "$ADB" shell "printf 'X' | dd of=$f bs=1 seek=300000000 count=1 conv=notrunc 2>/dev/null"
  "$ADB" shell am force-stop $PKG; launch
  wait_log "PACK_READY|PACK_STOPPED" 900 | tee "$dir/corrupt.log"
  "$ADB" logcat -d -s SealSpeak:* > "$dir/logcat.txt"
  grep -q "PACK_DOWNLOAD" "$dir/logcat.txt" && log "ok: the damaged pack was refused and fetched again" || log "note: no new fetch"
  grep -q PACK_READY "$dir/corrupt.log" && log "ok: ready again" || { log "FAIL"; exit 1; }
  ;;
kill)
  "$ADB" emu kill 2>/dev/null || true
  ;;
*) sed -n 2,15p "$0"; exit 2 ;;
esac
