#!/bin/bash
# Drives the test app on the arm64 emulator (no microphone there: recorded audio is played in). Steps:
#   emulator.sh boot                 boot the seal-test-341 AVD headless (4 GB RAM, API 35, arm64)
#   emulator.sh install              install the app + fake mail tool, push the speech pack and the fixture
#   emulator.sh conversation <secs> [speed] [--battery-sim]
#                                    one conversation of fixture audio, at real time unless speed says otherwise;
#                                    --battery-sim unplugs the emulator's fake battery and steps it down 1 % every
#                                    3 minutes, ONLY to exercise the drain arithmetic end to end (not a measurement)
#   emulator.sh share                press Send results, pick the fake mail app, check what it received
#   emulator.sh crash                start a conversation, crash the app with `am crash`, relaunch, check recovery
#   emulator.sh shots <dir>          screenshots, light and dark, idle and captioning
#   emulator.sh kill                 shut the emulator down
# Results land in $TESTAPP_OUT/emulator/.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
source "$HERE/env.sh"
ADB="$ANDROID_HOME/platform-tools/adb"
PKG=com.gileskayo.seal.test
ACT=$PKG/com.gileskayo.seal.testapp.MainActivity
AVD=seal-test-341
OUT="$TESTAPP_OUT/emulator"; mkdir -p "$OUT"
EXT=/sdcard/Android/data/$PKG/files
FIXTURE=conversation-loop.pcm
log() { echo "$(date '+%H:%M:%S') $*"; }

wait_log() {   # wait_log <pattern> <timeout s>
  local end=$(( $(date +%s) + $2 ))
  while [ "$(date +%s)" -lt "$end" ]; do
    "$ADB" logcat -d -s SealTestApp:I AndroidRuntime:E FakeMail:I 2>/dev/null | grep -qE "$1" && return 0
    sleep 3
  done
  return 1
}

tap_text() {   # tap the first view whose text or content-desc matches
  "$ADB" shell uiautomator dump /sdcard/ui.xml >/dev/null 2>&1
  local b; b=$("$ADB" shell cat /sdcard/ui.xml | tr '>' '\n' | grep -E "(text|content-desc)=\"$1\"" | head -1 | sed -n 's/.*bounds="\[\([0-9]*\),\([0-9]*\)\]\[\([0-9]*\),\([0-9]*\)\]".*/\1 \2 \3 \4/p')
  [ -n "$b" ] || { echo "no view '$1' on screen"; return 1; }
  set -- $b; "$ADB" shell input tap $(( ($1 + $3) / 2 )) $(( ($2 + $4) / 2 ))
}

case "${1:-}" in
boot)
  if "$ADB" devices | grep -q "emulator-.*device$"; then log "emulator already up"; exit 0; fi
  nohup "$ANDROID_HOME/emulator/emulator" -avd "$AVD" -no-window -no-boot-anim -no-snapshot -no-audio \
    > "$OUT/emulator.log" 2>&1 &
  until "$ADB" devices | grep -q "emulator-.*device$"; do sleep 3; done
  until [ "$("$ADB" shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = "1" ]; do sleep 3; done
  log "booted: $("$ADB" shell getprop ro.product.model | tr -d '\r'), API $("$ADB" shell getprop ro.build.version.sdk | tr -d '\r')"
  "$ADB" shell settings put global window_animation_scale 0; "$ADB" shell settings put global transition_animation_scale 0
  "$ADB" shell settings put system screen_off_timeout 3600000; "$ADB" shell svc power stayon true
  ;;
install)
  "$ADB" install -r "$TESTAPP_OUT/apk-release/app.apk" >/dev/null
  "$ADB" install -r "$TESTAPP_OUT/apk-fake-mail/app.apk" >/dev/null
  # The app makes its own folders (a folder adb makes is the shell's, and the app could not read inside it).
  "$ADB" shell rm -rf $EXT/packs $EXT/fixtures
  "$ADB" shell am start -W -n "$ACT" >/dev/null; sleep 2; "$ADB" shell am force-stop $PKG
  for f in encoder.int8.onnx decoder.int8.onnx joiner.int8.onnx tokens.txt; do
    "$ADB" push "$PARAKEET_PACK/$f" $EXT/packs/parakeet-v3-int8/ >/dev/null
  done
  "$ADB" push "$TESTAPP_ROOT/fixtures/$FIXTURE" $EXT/fixtures/ >/dev/null
  log "installed; pack: $("$ADB" shell du -sh $EXT/packs | tr -d '\r')"
  ;;
conversation)
  secs=${2:?seconds}; speed=${3:-1.0}; sim=${4:-}
  name="conversation-${secs}s-x$speed"; d="$OUT/$name"; rm -rf "$d"; mkdir -p "$d"
  "$ADB" shell am force-stop $PKG; "$ADB" shell rm -rf $EXT/results; "$ADB" logcat -c
  if [ "$sim" = --battery-sim ]; then "$ADB" emu power ac off >/dev/null; "$ADB" emu power status discharging >/dev/null; "$ADB" emu power capacity 100 >/dev/null; fi
  "$ADB" shell am start -n "$ACT" --es fixture $FIXTURE --ed fixture_seconds "$secs" --ed speed "$speed" --ez autostart true >/dev/null
  wait_log "CONVERSATION_STARTED|start failed" 600 || true
  "$ADB" logcat -d -s SealTestApp:I | grep -q CONVERSATION_STARTED || { log "did not start"; "$ADB" logcat -d > "$d/logcat.txt"; grep -A3 "start failed" "$d/logcat.txt" | head -5; exit 1; }
  log "started: $secs s of audio at x$speed"
  t0=$(date +%s); cap=100; step=0
  while ! "$ADB" logcat -d -s SealTestApp:I | grep -q CONVERSATION_DONE; do
    sleep 20
    el=$(( $(date +%s) - t0 ))
    if [ "$sim" = --battery-sim ] && [ $(( el / 180 )) -gt $step ]; then step=$(( el / 180 )); cap=$(( 100 - step )); "$ADB" emu power capacity $cap >/dev/null; fi
    if [ $(( el % 300 )) -lt 20 ]; then
      "$ADB" shell dumpsys meminfo $PKG | grep -E "TOTAL PSS|TOTAL RSS" | head -2 | tr -s ' ' | sed "s/^/  t=${el}s meminfo:/" | tee -a "$d/meminfo.txt"
    fi
    "$ADB" shell pidof $PKG >/dev/null || { log "app died"; break; }
    [ $el -gt $(( secs * 2 + 900 )) ] && { log "timeout"; break; }
  done
  [ "$sim" = --battery-sim ] && { "$ADB" emu power ac on >/dev/null; "$ADB" emu power status charging >/dev/null; }
  "$ADB" logcat -d > "$d/logcat.txt"
  "$ADB" pull $EXT/results/seal-results.json "$d/" >/dev/null && "$ADB" pull $EXT/results/seal-results.txt "$d/" >/dev/null
  log "done in $(( $(date +%s) - t0 )) s; results in $d"
  grep -E "FATAL|AndroidRuntime" "$d/logcat.txt" | head -5 || true
  ;;
share)
  d="$OUT/share"; rm -rf "$d"; mkdir -p "$d"
  "$ADB" shell am force-stop $PKG; "$ADB" shell am force-stop com.gileskayo.seal.fakemail
  "$ADB" shell rm -rf /sdcard/Android/data/com.gileskayo.seal.fakemail/files; "$ADB" logcat -c
  "$ADB" shell am start -W -n "$ACT" >/dev/null; sleep 3
  tap_text "Send results"; sleep 4
  "$ADB" exec-out screencap -p > "$d/share-sheet.png"
  tap_text "Fake mail \(test\)" || { sleep 3; tap_text "Fake mail \(test\)"; }
  wait_log RECEIVED 60 || { log "fake mail got nothing"; exit 1; }
  sleep 1; "$ADB" exec-out screencap -p > "$d/fake-mail.png"
  "$ADB" pull /sdcard/Android/data/com.gileskayo.seal.fakemail/files/received.txt "$d/" >/dev/null
  "$ADB" pull /sdcard/Android/data/com.gileskayo.seal.fakemail/files/attachment.json "$d/" >/dev/null
  "$ADB" pull /sdcard/Android/data/com.gileskayo.seal.fakemail/files/body.txt "$d/" >/dev/null
  cat "$d/received.txt"
  ;;
crash)
  d="$OUT/crash"; rm -rf "$d"; mkdir -p "$d"
  "$ADB" shell am force-stop $PKG; "$ADB" logcat -c
  "$ADB" shell am start -n "$ACT" --es fixture $FIXTURE --ed fixture_seconds 600 --ez autostart true >/dev/null
  wait_log CONVERSATION_STARTED 300; sleep 40   # past two checkpoints
  log "crashing the app"; "$ADB" shell am crash $PKG; sleep 5
  "$ADB" shell pidof $PKG >/dev/null && log "still alive?" || log "app is gone"
  "$ADB" shell am start -W -n "$ACT" >/dev/null; sleep 4
  "$ADB" shell rm -rf $EXT/results
  "$ADB" shell am force-stop $PKG
  # One more launch that writes results (a 2 s fixture conversation) so adb can read the file.
  "$ADB" logcat -c
  "$ADB" shell am start -n "$ACT" --es fixture $FIXTURE --ed fixture_seconds 2 --ez autostart true >/dev/null
  wait_log CONVERSATION_DONE 300
  "$ADB" pull $EXT/results/seal-results.json "$d/" >/dev/null; "$ADB" pull $EXT/results/seal-results.txt "$d/" >/dev/null
  "$ADB" shell dumpsys activity exit-info $PKG | head -40 > "$d/exit-info.txt" || true
  grep -E '"ended_by"|"crashes"|"exit_reason_code"' "$d/seal-results.json"
  ;;
shots)
  dir=${2:?dir}; mkdir -p "$dir"
  for mode in light dark; do
    [ $mode = dark ] && "$ADB" shell cmd uimode night yes >/dev/null || "$ADB" shell cmd uimode night no >/dev/null
    "$ADB" shell am force-stop $PKG; sleep 1; "$ADB" shell am start -W -n "$ACT" >/dev/null; sleep 3
    "$ADB" exec-out screencap -p > "$dir/idle-$mode.png"
    "$ADB" shell am force-stop $PKG; "$ADB" logcat -c
    "$ADB" shell am start -n "$ACT" --es fixture $FIXTURE --ed fixture_seconds 90 --ez autostart true >/dev/null
    wait_log CONVERSATION_STARTED 300; sleep 45
    "$ADB" exec-out screencap -p > "$dir/captioning-$mode.png"
    wait_log CONVERSATION_DONE 300 || true; sleep 2
    "$ADB" exec-out screencap -p > "$dir/saved-$mode.png"
  done
  "$ADB" shell cmd uimode night no >/dev/null
  ls -la "$dir"
  ;;
kill) "$ADB" emu kill >/dev/null 2>&1 || true ;;
*) sed -n 2,16p "$0"; exit 2 ;;
esac
