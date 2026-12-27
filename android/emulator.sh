#!/bin/bash
# Drives Seal Speak (#411) on an emulator the iPhone 17's size (1206x2622 px at 3x, so 402x874 dp = the simulator's
# 402x874 pt). The emulator has no microphone: recorded audio is played in instead (--es fixture). Steps:
#   emulator.sh boot                       boot the seal-411 AVD headless (API 35 image, arm64, 4 GB)
#   emulator.sh install                    install the debug APK, push the speech pack and the fixtures
#   emulator.sh shots <dir>                the iPhone demo conversation, Paper and Harbor, listening and paused
#   emulator.sh live <dir>                 real captions from a recorded clip, screenshot mid-conversation
#   emulator.sh mic <dir>                  microphone: denied, denied for good, Open Settings, turned on, Start
#   emulator.sh conversation <secs> [fixture]   one conversation, real time; memory every 5 min; results pulled
#   emulator.sh latency <runs>             the iPhone's latency check: latency-fixture at real time, a warm-up, then <runs>
#   emulator.sh settings <dir>             Settings and its pages (#440), the pairs tools/iphone-settings-shots.sh takes
#   emulator.sh saved <dir>                Save on the dim and Saved conversations (#442), the pairs tools/iphone-saved-shots.sh takes
#   emulator.sh saved-flow <dir>           #442 by real taps: Save, the list icon, open, Share sheet, hold, Delete
#   emulator.sh facetoface <dir>           the face-to-face split (#443) on the seal-443 tablet emulator (SEAL_AVD=seal-443),
#                                          the pairs tools/iphone-facetoface-shots.sh takes on the iPad mini simulator
#   emulator.sh facetoface-flow <dir>      #443 by real taps: pick, pick across, pick again, turn sideways and font size
#                                          mid-conversation, the back gesture, Face to face again, Stop
#   emulator.sh labels <dir>               #438: the Listening light, "no one is talking", can't hear, the sound labels
#                                          demo; the pairs tools/iphone-labels-shots.sh takes
#   emulator.sh labels-live <dir>          #438: real captions of the golden AMI meeting with live speaker labels from the
#                                          iPhone engine's own segments (a scripted speaker engine: no Android model yet)
#   emulator.sh kill                       shut the emulator down
# Results land in $SEAL_ANDROID_ROOT/emulator/.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
source "$HERE/env.sh"
ADB="$ANDROID_HOME/platform-tools/adb"
PKG=com.gileskayo.captions
ACT=$PKG/com.gileskayo.seal.MainActivity
AVD=${SEAL_AVD:-seal-411}   # seal-443: the iPad mini simulator's size (1488x2266 px at 2x, 744x1133 dp), for the split
OUT="$SEAL_ANDROID_ROOT/emulator"; mkdir -p "$OUT"
EXT=/sdcard/Android/data/$PKG/files
APK="$HERE/app/build/outputs/apk/debug/app-debug.apk"
log() { echo "$(date '+%H:%M:%S') $*"; }

wait_log() {   # wait_log <pattern> <timeout s>
  local end=$(( $(date +%s) + $2 ))
  while [ "$(date +%s)" -lt "$end" ]; do
    "$ADB" logcat -d -s SealSpeak:I AndroidRuntime:E 2>/dev/null | grep -qE "$1" && return 0
    sleep 2
  done
  return 1
}

ui_dump() { "$ADB" shell uiautomator dump /sdcard/ui.xml >/dev/null 2>&1; "$ADB" shell cat /sdcard/ui.xml; }
on_screen() { ui_dump | grep -qE "(text|content-desc)=\"$1\""; }
tap_text() {   # tap the first view whose text or content-desc matches
  local b; b=$(ui_dump | tr '>' '\n' | grep -E "(text|content-desc)=\"$1\"" | head -1 | sed -n 's/.*bounds="\[\([0-9]*\),\([0-9]*\)\]\[\([0-9]*\),\([0-9]*\)\]".*/\1 \2 \3 \4/p')
  [ -n "$b" ] || { echo "no view '$1' on screen"; return 1; }
  set -- $b; "$ADB" shell input tap $(( ($1 + $3) / 2 )) $(( ($2 + $4) / 2 ))
}
expect() { if on_screen "$1"; then log "  ok: \"$1\" on screen"; else log "  FAIL: \"$1\" not on screen"; ui_dump > "$2/ui-fail.xml"; return 1; fi; }

# Android's status bar in demo mode: 9:41, full battery, like the simulator's override.
demo_bar() {
  "$ADB" shell settings put global sysui_demo_allowed 1
  "$ADB" shell am broadcast -a com.android.systemui.demo -e command enter >/dev/null
  "$ADB" shell am broadcast -a com.android.systemui.demo -e command clock -e hhmm 0941 >/dev/null
  "$ADB" shell am broadcast -a com.android.systemui.demo -e command battery -e level 100 -e plugged false >/dev/null
  "$ADB" shell am broadcast -a com.android.systemui.demo -e command network -e wifi show -e level 4 >/dev/null
  "$ADB" shell am broadcast -a com.android.systemui.demo -e command notifications -e visible false >/dev/null
}

case "${1:-}" in
boot)
  if "$ADB" devices | grep -q "emulator-.*device$"; then log "emulator already up"; exit 0; fi
  nohup "$ANDROID_HOME/emulator/emulator" -avd "$AVD" -no-window -no-boot-anim -no-snapshot -no-audio \
    > "$OUT/emulator.log" 2>&1 &
  until "$ADB" devices | grep -q "emulator-.*device$"; do sleep 3; done
  until [ "$("$ADB" shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = "1" ]; do sleep 3; done
  log "booted: $("$ADB" shell wm size | tr -d '\r' | tail -1), density $("$ADB" shell wm density | tr -d '\r' | tail -1), API $("$ADB" shell getprop ro.build.version.sdk | tr -d '\r')"
  # Window transitions off (screenshots settle sooner); the app's own animations stay on.
  "$ADB" shell settings put global window_animation_scale 0; "$ADB" shell settings put global transition_animation_scale 0
  "$ADB" shell settings put system screen_off_timeout 3600000; "$ADB" shell svc power stayon true
  ;;
install)
  "$ADB" install -r "$APK" >/dev/null
  "$ADB" shell am start -W -n "$ACT" >/dev/null; sleep 2; "$ADB" shell am force-stop $PKG
  # Right after boot the shared storage can still be mounting: wait until the app's folder can be read.
  for _ in $(seq 1 30); do "$ADB" shell ls $EXT/packs >/dev/null 2>&1 && break; sleep 3; done
  if [ "$("$ADB" shell ls $EXT/packs/parakeet-v3-int8/ 2>/dev/null | grep -c onnx)" != 3 ]; then
    for f in encoder.int8.onnx decoder.int8.onnx joiner.int8.onnx tokens.txt; do
      "$ADB" push "$PARAKEET_PACK/$f" $EXT/packs/parakeet-v3-int8/ >/dev/null
    done
  fi
  for f in "$SEAL_ANDROID_ROOT"/fixtures/*.pcm; do "$ADB" push "$f" $EXT/fixtures/ >/dev/null; done
  log "installed $(stat -f %z "$APK") bytes; pack: $("$ADB" shell du -sh $EXT/packs | tr -d '\r')"
  ;;
shots)
  dir=${2:?dir}; mkdir -p "$dir"; demo_bar
  for theme in paper harbor; do
    for demo in static paused; do
      "$ADB" shell am force-stop $PKG
      "$ADB" shell am start -W -n "$ACT" --es demo $demo --es theme $theme >/dev/null; sleep 4
      name=$([ $demo = static ] && echo listening || echo paused)
      "$ADB" exec-out screencap -p > "$dir/$name-$theme.png"; log "$dir/$name-$theme.png"
    done
  done
  ;;
settings)
  # #440: every Settings state the iPhone pairs have (tools/iphone-settings-shots.sh, same names), Paper and Harbor.
  dir=${2:?dir}; mkdir -p "$dir"; demo_bar
  shot() {   # shot <name> <extras...>
    local name=$1; shift
    "$ADB" shell am force-stop $PKG
    "$ADB" shell am start -W -n "$ACT" --es demo paused "$@" >/dev/null; sleep 4
    "$ADB" exec-out screencap -p > "$dir/$name.png"; log "$dir/$name.png"
  }
  "$ADB" shell settings put system font_scale 1.0
  for t in paper harbor; do
    shot settings-top-$t --es settings main --es theme $t
    shot settings-quiet-$t --es settings main --es theme $t --es section idleStop --ei measured 4
    shot settings-language-$t --es settings main --es theme $t --es section language
    shot language-list-$t --es settings language --es theme $t --es languages iphone
    shot credits-$t --es settings credits --es theme $t
  done
  shot settings-about-paper --es settings main --es theme paper --es section about
  shot settings-serbian-paper --es settings main --es theme paper --es language sr-RS --es section language
  shot settings-serbian-lettering-paper --es settings main --es theme paper --es language sr-RS --es section lettering
  shot language-list-hebrew-paper --es settings language --es theme paper --es languages iphone --es languageRow he-IL
  shot language-list-hebrew-harbor --es settings language --es theme harbor --es languages iphone --es languageRow he-IL
  shot language-downloading-paper --es settings language --es theme paper --es languages iphone --es languageDownload he-IL --ef progress 0.42
  shot language-offline-paper --es settings language --es theme paper --es languages iphone --es languageDownload he-IL --es languageProblem offline
  shot language-list-android-paper --es settings language --es theme paper
  shot license-paper --es settings license --es theme paper
  shot test-version-paper --es settings test --es theme paper --ei measured 4
  shot settings-harbor-typewriter-largest --es settings main --es theme harbor --es font monospaced --ei size 4
  # The iPhone's largest standard text size (xxxLarge, body 23 pt against 17: 1.353) as Android's font scale.
  "$ADB" shell settings put system font_scale 1.353; sleep 2
  shot settings-top-large-paper --es settings main --es theme paper
  shot settings-quiet-large-paper --es settings main --es theme paper --es section idleStop --ei measured 4
  shot language-list-large-paper --es settings language --es theme paper --es languages iphone
  "$ADB" shell settings put system font_scale 1.0
  "$ADB" shell am force-stop $PKG
  ;;
saved)
  # #442: every Saved state the iPhone pairs have (tools/iphone-saved-shots.sh, same names), plus Android-only ones.
  dir=${2:?dir}; mkdir -p "$dir"; demo_bar
  shot() {   # shot <name> <extras...>
    local name=$1; shift
    "$ADB" shell am force-stop $PKG
    "$ADB" shell am start -W -n "$ACT" --es demo paused "$@" >/dev/null; sleep ${WAIT:-4}
    "$ADB" exec-out screencap -p > "$dir/$name.png"; log "$dir/$name.png"
  }
  "$ADB" shell settings put system font_scale 1.0
  for t in paper harbor; do shot paused-save-$t --es theme $t --es saved empty; done
  WAIT=5 shot paused-saved-paper --es theme paper --ez savedState true --es saved empty
  shot paused-cleared-paper --es theme paper --ez veilCleared true
  shot saved-empty-paper --es theme paper --es saved empty --es open saved
  for t in paper harbor; do shot saved-list-$t --es theme $t --es saved seed --es open saved; done
  shot saved-deleteall-paper --es theme paper --es saved seed --es open deleteall
  for t in paper harbor; do shot conversation-$t --es theme $t --es saved seed --es open conversation; done
  shot conversation-cleared-paper --es theme paper --es saved seed --es open conversation --ez veilCleared true
  shot saved-corrupt-paper --es theme paper --es saved corrupt --es open saved
  shot saved-rtl-paper --es theme paper --es saved rtl --es open saved
  # Android only (no iPhone flag reaches them): [ Delete ]'s question, Hebrew/Arabic opened, hours of words.
  shot conversation-delete-paper --es theme paper --es saved seed --es open delete
  shot conversation-rtl-paper --es theme paper --es saved rtl --es open conversation --ez veilCleared true
  WAIT=6 shot conversation-huge-paper --es theme paper --es saved huge --es open conversation --ez veilCleared true
  # Turned sideways: the page follows (the activity keeps its state through rotation).
  "$ADB" shell settings put system accelerometer_rotation 0; "$ADB" shell settings put system user_rotation 1; sleep 2; demo_bar
  WAIT=5 shot conversation-landscape-paper --es theme paper --es saved seed --es open conversation
  "$ADB" shell settings put system user_rotation 0; sleep 2
  # The iPhone's largest standard text size (xxxLarge, body 23 pt against 17: 1.353) as Android's font scale.
  "$ADB" shell settings put system font_scale 1.353; sleep 2; demo_bar   # a font change leaves demo mode
  shot saved-list-large-paper --es theme paper --es saved seed --es open saved
  shot conversation-large-paper --es theme paper --es saved seed --es open conversation
  shot paused-save-large-paper --es theme paper --es saved empty
  "$ADB" shell settings put system font_scale 1.0
  "$ADB" shell am force-stop $PKG
  ;;
saved-flow)
  # #442: the real taps, no demo flags for the saving: Save on the dim, the list icon, open, Share, Delete.
  dir=${2:?dir}; mkdir -p "$dir"; demo_bar
  "$ADB" shell am force-stop $PKG
  "$ADB" shell am start -W -n "$ACT" --es demo paused --es theme paper --es saved empty >/dev/null; sleep 4
  log "1. [ Save ] on the dim"; tap_text "Save conversation"; sleep 0.3
  "$ADB" exec-out screencap -p > "$dir/flow-1-check.png"; sleep 1.5
  expect "Conversation saved" "$dir"; "$ADB" exec-out screencap -p > "$dir/flow-2-saved.png"
  log "2. [ New ] now starts at once (nothing unsaved)"; tap_text "Start a new conversation"; sleep 1.5
  expect "Ready" "$dir"
  log "3. the list icon"; tap_text "Saved conversations"; sleep 2
  expect "Kept for 30 days, then deleted." "$dir"; "$ADB" exec-out screencap -p > "$dir/flow-3-list.png"
  log "4. open it"; tap_text "Today, .*"; sleep 2
  expect "Share this conversation" "$dir"; "$ADB" exec-out screencap -p > "$dir/flow-4-open.png"
  log "5. Share opens Android's share sheet"; tap_text "Share this conversation"; sleep 3
  "$ADB" exec-out screencap -p > "$dir/flow-5-share.png"
  top=$("$ADB" shell dumpsys activity activities | grep -E "topResumedActivity" | head -1); echo "   top: $top"
  echo "$top" | grep -qiE "chooser|resolver|intentresolver" && log "  ok: share sheet" || log "  FAIL: no share sheet"
  "$ADB" shell input keyevent BACK; sleep 2
  log "6. tap the dim, then hold empty space brings it back"; tap_text "Saved conversation"; sleep 1.5
  "$ADB" exec-out screencap -p > "$dir/flow-6-cleared.png"
  "$ADB" shell input swipe 600 2300 600 2300 1200; sleep 1.5
  expect "Delete this conversation" "$dir"
  log "7. [ Delete ] asks, [ Delete ] deletes, back on the empty list"; tap_text "Delete this conversation"; sleep 1.5
  "$ADB" exec-out screencap -p > "$dir/flow-7-asking.png"
  tap_text "Delete"; sleep 2
  expect "Conversations you save show up here." "$dir"; "$ADB" exec-out screencap -p > "$dir/flow-8-empty.png"
  "$ADB" logcat -d -s SealSpeak:* AndroidRuntime:E | grep -E "FATAL|save failed|delete failed" | head -5 || true
  "$ADB" shell am force-stop $PKG
  ;;
facetoface)
  # #443: every split state the iPhone pairs have (tools/iphone-facetoface-shots.sh, same names). --ez fast true plays
  # the iPhone's flow at once to the step; the iPhone plays it at its own pace and is shot once it holds.
  dir=${2:?dir}; mkdir -p "$dir"; demo_bar
  shot() {   # shot <name> <step> <extras...>
    local name=$1 step=$2; shift 2
    "$ADB" shell am force-stop $PKG
    "$ADB" shell am start -W -n "$ACT" --es demo paused --es facetoface "$step" --ez fast true "$@" >/dev/null; sleep ${WAIT:-4}
    "$ADB" exec-out screencap -p > "$dir/$name.png"; log "$dir/$name.png"
  }
  "$ADB" shell settings put system font_scale 1.0
  for t in paper harbor; do
    shot ftf-choose-$t choose --es theme $t
    shot ftf-both-$t both --es theme $t
    shot ftf-paused-$t paused --es theme $t
  done
  shot ftf-one-paper one --es theme paper
  shot ftf-both-said-paper both --ez saidOpen true --es theme paper
  shot ftf-repick-paper repick --es theme paper
  shot ftf-resumed-paper resumed --es theme paper
  # Stop leaves the split: the both step, then Stop tapped, as the iPhone's -ClarityDemoFaceToFaceStopAfter both.
  "$ADB" shell am force-stop $PKG
  "$ADB" shell am start -W -n "$ACT" --es demo paused --es facetoface both --ez fast true --es theme paper >/dev/null; sleep 3
  tap_text "Stop captions"; sleep 2
  "$ADB" exec-out screencap -p > "$dir/ftf-left-paper.png"; log "$dir/ftf-left-paper.png"
  # Sideways, mid-conversation.
  "$ADB" shell settings put system accelerometer_rotation 0; "$ADB" shell settings put system user_rotation 1; sleep 2; demo_bar
  shot ftf-both-landscape-paper both --es theme paper
  "$ADB" shell settings put system user_rotation 0; sleep 2; demo_bar
  # Right to left: the app in Arabic (Android's per-app language), the way the iPhone's forced right-to-left lays out.
  "$ADB" shell cmd locale set-app-locales $PKG --user 0 --locales ar >/dev/null 2>&1 || true; sleep 1
  shot ftf-both-rtl-paper both --es theme paper
  "$ADB" shell cmd locale set-app-locales $PKG --user 0 --locales "" >/dev/null 2>&1 || true
  # The iPhone's largest standard text size (xxxLarge, 1.353) as Android's font scale.
  "$ADB" shell settings put system font_scale 1.353; sleep 2; demo_bar
  shot ftf-both-large-paper both --es theme paper
  shot ftf-choose-large-paper choose --es theme paper
  "$ADB" shell settings put system font_scale 1.0
  "$ADB" shell am force-stop $PKG
  ;;
facetoface-flow)
  # #443 by real taps (only the opening of the split is a demo flag, as Android has no translation yet).
  dir=${2:?dir}; mkdir -p "$dir"; demo_bar; fail=0
  ck() { expect "$1" "$dir" || fail=1; }
  "$ADB" shell settings put system font_scale 1.0
  "$ADB" shell am force-stop $PKG; "$ADB" logcat -c
  "$ADB" shell am start -W -n "$ACT" --es demo paused --es facetoface choose --ez fast true --es theme paper >/dev/null; sleep 4
  log "1. both lists, Stop already there"; ck "Choose your language"; ck "Tap your language to start"
  log "2. her half picks English (the lower English)"
  b=$(ui_dump | tr '>' '\n' | grep -E 'content-desc="English"' | sed -n 's/.*bounds="\[\([0-9]*\),\([0-9]*\)\]\[\([0-9]*\),\([0-9]*\)\]".*/\1 \2 \3 \4/p' | sort -k2 -n | tail -1)
  set -- $b; "$ADB" shell input tap $(( ($1 + $3) / 2 )) $(( ($2 + $4) / 2 )); sleep 2
  ck "Listening. Waiting for the other person to pick"; ck "Stop captions"
  "$ADB" exec-out screencap -p > "$dir/flow-1-one.png"
  log "3. the other half picks Español"; tap_text "Español"; sleep 2
  ck "Listening"; "$ADB" exec-out screencap -p > "$dir/flow-2-both.png"
  log "4. her language name: her list again, captions carry on"; tap_text "English"; sleep 1.5
  ck "Tap a language to switch"; "$ADB" exec-out screencap -p > "$dir/flow-3-repick.png"
  log "5. the same language again closes the list"; tap_text "English"; sleep 1.5
  ck "Listening"
  log "6. turned sideways mid-conversation: still the split, same lines"
  "$ADB" shell settings put system accelerometer_rotation 0; "$ADB" shell settings put system user_rotation 1; sleep 3
  ck "Listening"; ck "Stop captions"; "$ADB" exec-out screencap -p > "$dir/flow-4-sideways.png"
  "$ADB" shell settings put system user_rotation 0; sleep 3
  log "7. the biggest font size mid-conversation"; "$ADB" shell settings put system font_scale 1.353; sleep 3
  ck "Listening"; ck "Great, thank you[^\"]*much"; "$ADB" exec-out screencap -p > "$dir/flow-5-large.png"
  "$ADB" shell settings put system font_scale 1.0; sleep 2
  log "8. the back gesture leaves the split, the conversation kept"; "$ADB" shell input keyevent BACK; sleep 2
  ck "Face to face"; ck "Save conversation"; "$ADB" exec-out screencap -p > "$dir/flow-6-back.png"
  top=$("$ADB" shell dumpsys activity activities | grep -E "topResumedActivity" | head -1)
  echo "$top" | grep -q "$PKG" && log "  ok: still in the app" || { log "  FAIL: back left the app"; fail=1; }
  log "9. Face to face again: both lists, fresh"; tap_text "Face to face"; sleep 2
  ck "Tap your language to start"; "$ADB" exec-out screencap -p > "$dir/flow-7-again.png"
  log "10. Stop before anyone has picked leaves too"
  ck "Stop captions"; tap_text "Stop captions"; sleep 2; ck "Face to face"
  "$ADB" logcat -d -s AndroidRuntime:E | grep -E "FATAL" | head -5 && fail=1 || true
  "$ADB" shell am force-stop $PKG
  log "facetoface-flow: $([ $fail = 0 ] && echo PASS || echo FAIL)"
  ;;
labels)
  dir=${2:?dir}; mkdir -p "$dir"; demo_bar
  for theme in paper harbor; do
    for show in static listening noonetalking canthear sounds; do
      "$ADB" shell am force-stop $PKG
      case $show in
        static) extra=(--es demo static) ;;
        sounds) extra=(--es demo sounds) ;;
        *) extra=(--es demo static --es show $show) ;;
      esac
      "$ADB" shell am start -W -n "$ACT" "${extra[@]}" --es theme $theme >/dev/null; sleep ${WAIT:-6}
      "$ADB" exec-out screencap -p > "$dir/$show-$theme.png"; log "$dir/$show-$theme.png"
    done
  done
  # The light over time: it eases between the pretend room's levels every 0.6 s.
  "$ADB" shell am force-stop $PKG
  "$ADB" shell am start -W -n "$ACT" --es demo static --es show listening --es theme paper >/dev/null; sleep 6
  for i in 1 2 3 4 5 6; do "$ADB" exec-out screencap -p > "$dir/light-seq-$i.png"; sleep 0.3; done
  "$ADB" shell am force-stop $PKG
  ;;
labels-live)
  # Needs fixtures/golden's AMI minute pushed as ami-meeting.pcm and its golden speakers file (labels-live does both).
  dir=${2:?dir}; mkdir -p "$dir"; demo_bar
  G="$HERE/../fixtures/golden/speakers"
  python3 -c "import wave,sys; w=wave.open(sys.argv[1]); assert (w.getframerate(),w.getnchannels(),w.getsampwidth())==(16000,1,2); open(sys.argv[2],'wb').write(w.readframes(w.getnframes()))" \
    "$G/audio/ami-ES2004a-Array1-01-08m00s-60s.wav" "$OUT/ami-meeting.pcm"
  "$ADB" push "$OUT/ami-meeting.pcm" $EXT/fixtures/ >/dev/null; "$ADB" push "$G/speakers-ami-overlap.json" $EXT/fixtures/ >/dev/null
  "$ADB" shell am force-stop $PKG; "$ADB" logcat -c
  "$ADB" shell am start -n "$ACT" --es fixture ami-meeting.pcm --es speakers speakers-ami-overlap.json --ed fixture_seconds ${SECS:-75} \
    --ez autostart true --es theme ${THEME:-paper} >/dev/null
  wait_log "CONVERSATION_STARTED|start failed" 300
  for t in 20 40 58; do sleep 20; "$ADB" exec-out screencap -p > "$dir/live-labels-$t.png"; ui_dump > "$dir/labels-ui-$t.xml"; log "$dir/live-labels-$t.png"; done
  wait_log RESULTS_EXPORTED 300 || true; sleep 2
  "$ADB" exec-out screencap -p > "$dir/live-labels-stopped.png"; log "$dir/live-labels-stopped.png"
  "$ADB" logcat -d -s SealSpeak:I | grep -E "SPEAKER_ENGINE|SOUND_ENGINE|ACTIVITY|CONVERSATION|FIRST_CAPTION|DELAY_WINDOW" | tee "$dir/labels-log.txt"
  ui_dump > "$dir/labels-ui.xml"
  "$ADB" logcat -d -s AndroidRuntime:E | grep -E "FATAL" | head -5 || true
  ;;
live)
  dir=${2:?dir}; mkdir -p "$dir"; demo_bar
  "$ADB" shell am force-stop $PKG; "$ADB" logcat -c
  "$ADB" shell am start -n "$ACT" --es fixture conversation-loop.pcm --ed fixture_seconds 75 --ez autostart true >/dev/null
  wait_log "CONVERSATION_STARTED|start failed" 300; sleep 45
  "$ADB" exec-out screencap -p > "$dir/live-captioning.png"; log "$dir/live-captioning.png"
  wait_log RESULTS_EXPORTED 300 || true; sleep 2
  "$ADB" exec-out screencap -p > "$dir/live-stopped.png"; log "$dir/live-stopped.png"
  ;;
mic)
  dir=${2:?dir}; mkdir -p "$dir"; demo_bar
  "$ADB" shell am force-stop $PKG
  "$ADB" shell pm revoke $PKG android.permission.RECORD_AUDIO 2>/dev/null || true
  "$ADB" shell pm clear-permission-flags $PKG android.permission.RECORD_AUDIO user-set user-fixed 2>/dev/null || true
  "$ADB" logcat -c
  "$ADB" shell am start -W -n "$ACT" >/dev/null; sleep 3
  log "1. fresh: Ready, Start captions"; expect "Ready" "$dir"; expect "Start captions" "$dir"
  "$ADB" exec-out screencap -p > "$dir/mic-1-ready.png"
  tap_text "Start captions"; sleep 6
  "$ADB" exec-out screencap -p > "$dir/mic-2-android-asks.png"
  log "2. Android asks; say no"; tap_text "Don.t allow"; sleep 2
  expect "The microphone is off." "$dir"; expect "Start captions" "$dir"
  "$ADB" exec-out screencap -p > "$dir/mic-3-denied-once.png"
  log "3. Start again asks again; no for good"; tap_text "Start captions"; sleep 3; tap_text "Don.t allow"; sleep 2
  expect "Open Settings" "$dir"
  "$ADB" exec-out screencap -p > "$dir/mic-4-denied-for-good.png"
  log "4. Open Settings opens the app's page"; tap_text "Open Settings"; sleep 3
  top=$("$ADB" shell dumpsys activity activities | grep -E "topResumedActivity|mResumedActivity" | head -1)
  echo "   top: $top"; echo "$top" | grep -q settings || { log "  FAIL: Settings did not open"; exit 1; }
  "$ADB" exec-out screencap -p > "$dir/mic-5-settings.png"
  log "5. turned on there (what the switch does), then back"
  "$ADB" shell pm grant $PKG android.permission.RECORD_AUDIO; sleep 1
  "$ADB" shell input keyevent BACK; sleep 3
  expect "Ready" "$dir"; expect "Start captions" "$dir"
  "$ADB" exec-out screencap -p > "$dir/mic-6-back-ready.png"
  log "6. Start captions now starts (no question)"; tap_text "Start captions"
  wait_log "CONVERSATION_STARTED|start failed" 300 || true; sleep 3
  "$ADB" exec-out screencap -p > "$dir/mic-7-started.png"
  "$ADB" logcat -d -s SealSpeak:I | grep -E "MIC_|CONVERSATION|start failed" | tee "$dir/mic-log.txt"
  if on_screen "Stop captions"; then log "  ok: captioning from the microphone"; else log "  (did not reach Listening: see mic-7-started.png)"; fi
  "$ADB" shell am force-stop $PKG
  ;;
conversation)
  secs=${2:?seconds}; fixture=${3:-conversation-loop.pcm}
  name="conversation-${secs}s-${fixture%.pcm}"; d="$OUT/$name"; rm -rf "$d"; mkdir -p "$d"
  "$ADB" shell am force-stop $PKG; "$ADB" shell rm -rf $EXT/results; "$ADB" logcat -c
  # EXTRA: more intent extras, e.g. EXTRA="--es speakers speakers-ami-overlap.json" (#438: labels on, after labels-live)
  "$ADB" shell am start -n "$ACT" --es fixture "$fixture" --ed fixture_seconds "$secs" --ez autostart true ${EXTRA:-} >/dev/null
  wait_log "CONVERSATION_STARTED|start failed" 600 || true
  "$ADB" logcat -d -s SealSpeak:I | grep -q CONVERSATION_STARTED || { log "did not start"; "$ADB" logcat -d > "$d/logcat.txt"; exit 1; }
  log "started: $secs s of $fixture"
  t0=$(date +%s); last=-300
  while ! "$ADB" logcat -d -s SealSpeak:I | grep -q RESULTS_EXPORTED; do
    sleep 10
    el=$(( $(date +%s) - t0 ))
    if [ $(( el - last )) -ge 300 ]; then
      last=$el
      pss=$("$ADB" shell dumpsys meminfo $PKG | grep -E "TOTAL PSS" | head -1 | tr -s ' ')
      echo "t=${el}s $pss" | tee -a "$d/meminfo.txt"
    fi
    "$ADB" shell pidof $PKG >/dev/null || { log "app died"; break; }
    [ $el -gt $(( secs * 2 + 900 )) ] && { log "timeout"; break; }
  done
  "$ADB" logcat -d > "$d/logcat.txt"
  "$ADB" pull $EXT/results/seal-results.json "$d/" >/dev/null && "$ADB" pull $EXT/results/seal-results.txt "$d/" >/dev/null
  grep -E "FIRST_CAPTION" "$d/logcat.txt" | head -1 || true
  grep -oE "DELAY_WINDOW .*" "$d/logcat.txt" | tee "$d/delay-windows.txt" || true
  log "done in $(( $(date +%s) - t0 )) s; results in $d"
  grep -E "FATAL" "$d/logcat.txt" | head -5 || true
  ;;
latency)
  runs=${2:-3}
  # One warm-up conversation first, discarded: the first decodes after a launch also pay for loading the pack from
  # flash and onnxruntime's first-run setup (the iPhone's check measures a loaded engine too; first caption is apart).
  "$0" conversation 22 latency-fixture.pcm >/dev/null
  for i in $(seq 1 "$runs"); do
    "$0" conversation 22 latency-fixture.pcm >/dev/null
    d="$OUT/conversation-22s-latency-fixture"; mkdir -p "$OUT/latency-$i"; cp "$d"/* "$OUT/latency-$i/"
    first=$(grep -o "FIRST_CAPTION ms=[0-9]*" "$d/logcat.txt" | head -1 | cut -d= -f2)
    python3 -c "import json,sys; c=json.load(open('$d/seal-results.json'))['conversations'][-1]; print('run $i: caption delay median', c.get('caption_delay_median_ms'), 'ms, p95', c.get('caption_delay_p95_ms'), 'ms, words', c.get('caption_delay_samples'), ', first caption $first ms')"
  done
  ;;
kill) "$ADB" emu kill >/dev/null 2>&1 || true ;;
*) sed -n 2,15p "$0"; exit 2 ;;
esac
