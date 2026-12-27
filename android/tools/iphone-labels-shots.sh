#!/bin/bash
# #438: the iPhone side of the live labels' screenshot pairs, on the iPhone 17 simulator (the seal-411 emulator's size),
# named as android/emulator.sh labels names its shots. Needs a Debug simulator build of CaptionSpike (the -ClarityDemo*
# flags are compiled out of Release); see iphone-settings-shots.sh for the build line.
#   iphone-labels-shots.sh <dd>/Build/Products/Debug-iphonesimulator/CaptionSpike.app <out dir>
# static: the demo conversation (no light: the demo sets Listening without the activity loop). listening: the
# -ClarityDemoShow listening room; after a second the activity loop says "No one is talking right now" (the demo's
# words never reach its tracker). canthear: the same loop overwrites the amber state within a second, so the iPhone
# side shows "No one is talking right now" too (a Debug demo quirk; the amber dot is drawn only on a real phone).
# sounds: -ClarityDemoSounds (#394).
set -euo pipefail
APP=${1:?CaptionSpike.app}; dir=${2:?out dir}; mkdir -p "$dir"
SIM=${SEAL_SIM:-$(xcrun simctl list devices available | sed -n 's/^ *iPhone 17 (\([0-9A-F-]*\)).*/\1/p' | head -1)}
BUNDLE=com.gileskayo.captions
xcrun simctl boot "$SIM" 2>/dev/null || true
xcrun simctl bootstatus "$SIM" -b >/dev/null
xcrun simctl status_bar "$SIM" override --time 9:41 --batteryState charged --batteryLevel 100 --wifiBars 3 --cellularBars 4
xcrun simctl install "$SIM" "$APP"
shot() {   # shot <name> <launch args...>
  local name=$1; shift
  xcrun simctl terminate "$SIM" $BUNDLE 2>/dev/null || true
  xcrun simctl launch "$SIM" $BUNDLE "$@" -ClarityDemoFont openDyslexic >/dev/null
  sleep "${WAIT:-8}"; xcrun simctl io "$SIM" screenshot "$dir/$name.png" >/dev/null 2>&1; echo "$dir/$name.png"
}
for theme in paper harbor; do
  shot static-$theme -ClarityDemoStatic -ClarityDemoTheme $theme
  shot listening-$theme -ClarityDemoShow listening -ClarityDemoStatic -ClarityDemoTheme $theme
  shot canthear-$theme -ClarityDemoShow canthear -ClarityDemoStatic -ClarityDemoTheme $theme
  shot sounds-$theme -ClarityDemoSounds -ClarityDemoStatic -ClarityDemoTheme $theme
done
xcrun simctl terminate "$SIM" $BUNDLE 2>/dev/null || true
