#!/bin/bash
# #440: the iPhone side of Settings' screenshot pairs, on the iPhone 17 simulator (the seal-411 emulator's size), named
# as android/emulator.sh settings names its shots. Needs a Debug simulator build of CaptionSpike (the -ClarityDemo*
# flags are compiled out of Release):
#   xcodebuild -project Apps/Spike/CaptionSpike.xcodeproj -scheme CaptionSpike -configuration Debug \
#     -destination 'generic/platform=iOS Simulator' -derivedDataPath <dd> CODE_SIGNING_ALLOWED=NO build
#   iphone-settings-shots.sh <dd>/Build/Products/Debug-iphonesimulator/CaptionSpike.app <out dir>
set -euo pipefail
APP=${1:?CaptionSpike.app}; dir=${2:?out dir}; mkdir -p "$dir"
SIM=${SEAL_SIM:-$(xcrun simctl list devices available | sed -n 's/^ *iPhone 17 (\([0-9A-F-]*\)).*/\1/p' | head -1)}
BUNDLE=com.gileskayo.captions
xcrun simctl boot "$SIM" 2>/dev/null || true
xcrun simctl bootstatus "$SIM" -b >/dev/null
xcrun simctl status_bar "$SIM" override --time 9:41 --batteryLevel 100 --batteryState charged --wifiBars 3 --cellularMode notSupported
xcrun simctl install "$SIM" "$APP"
shot() {   # shot <name> <launch args...>
  local name=$1; shift
  xcrun simctl terminate "$SIM" $BUNDLE 2>/dev/null || true
  # The app reads a flag's first value: a shot's own -ClarityDemoFont goes before the default one.
  xcrun simctl launch "$SIM" $BUNDLE -ClarityDemoStatic -ClarityDemoPaused "$@" -ClarityDemoFont openDyslexic >/dev/null; sleep 5
  xcrun simctl io "$SIM" screenshot "$dir/$name.png" >/dev/null 2>&1; echo "$dir/$name.png"
}
xcrun simctl ui "$SIM" content_size large
for t in paper harbor; do
  shot settings-top-$t -ClarityDemoSettings -ClarityDemoTheme $t
  shot settings-quiet-$t -ClarityDemoSettings -ClarityDemoTheme $t -ClarityDemoSettingsSection idleStop -ClarityDemoBeta -ClarityDemoBetaSeed
  shot settings-language-$t -ClarityDemoSettings -ClarityDemoTheme $t -ClarityDemoSettingsSection language
  shot language-list-$t -ClarityDemoSettings -ClarityDemoTheme $t -ClarityDemoSettingsPush language
  shot credits-$t -ClarityDemoSettings -ClarityDemoTheme $t -ClarityDemoSettingsPush credits
done
shot settings-about-paper -ClarityDemoSettings -ClarityDemoTheme paper -ClarityDemoSettingsSection about
shot settings-serbian-paper -ClarityDemoSettings -ClarityDemoTheme paper -ClarityDemoLanguage sr-RS -ClarityDemoSettingsSection language
shot settings-serbian-lettering-paper -ClarityDemoSettings -ClarityDemoTheme paper -ClarityDemoLanguage sr-RS -ClarityDemoSettingsSection lettering
shot language-list-hebrew-paper -ClarityDemoSettings -ClarityDemoTheme paper -ClarityDemoSettingsPush language -ClarityDemoLanguageRow he-IL
shot language-list-hebrew-harbor -ClarityDemoSettings -ClarityDemoTheme harbor -ClarityDemoSettingsPush language -ClarityDemoLanguageRow he-IL
shot language-downloading-paper -ClarityDemoSettings -ClarityDemoTheme paper -ClarityDemoSettingsPush language -ClarityDemoPack hold -ClarityDemoPackChoose he-IL
shot language-offline-paper -ClarityDemoSettings -ClarityDemoTheme paper -ClarityDemoSettingsPush language -ClarityDemoPack offline -ClarityDemoPackChoose he-IL
shot license-paper -ClarityDemoSettings -ClarityDemoTheme paper -ClarityDemoSettingsPush license
# No flag sets the text size: write the saved look (CaptionStyleStore's JSON) with the largest step, then put it back.
size() {   # size <0-4>: Paper colours; the theme and font flags then change only what they name
  xcrun simctl terminate "$SIM" $BUNDLE 2>/dev/null || true; sleep 1   # a running app writes its own copy back
  local json; json=$(python3 -c "import json,sys; c=lambda h:{'r':int(h[0:2],16)/255,'g':int(h[2:4],16)/255,'b':int(h[4:6],16)/255,'a':1.0}; print(json.dumps({'background':c('FAF5E6'),'text':c('141419'),'size':int(sys.argv[1]),'font':'openDyslexic','emphasisEffectsEnabled':True}))" "$1")
  xcrun simctl spawn "$SIM" defaults write $BUNDLE captionStyle.v3 -data "$(printf '%s' "$json" | xxd -p | tr -d '\n')"
}
size 4
shot settings-harbor-typewriter-largest -ClarityDemoSettings -ClarityDemoTheme harbor -ClarityDemoFont monospaced
size 2
xcrun simctl ui "$SIM" content_size extra-extra-extra-large
shot settings-top-large-paper -ClarityDemoSettings -ClarityDemoTheme paper
shot settings-quiet-large-paper -ClarityDemoSettings -ClarityDemoTheme paper -ClarityDemoSettingsSection idleStop -ClarityDemoBeta -ClarityDemoBetaSeed
shot language-list-large-paper -ClarityDemoSettings -ClarityDemoTheme paper -ClarityDemoSettingsPush language
xcrun simctl ui "$SIM" content_size large
xcrun simctl terminate "$SIM" $BUNDLE 2>/dev/null || true
