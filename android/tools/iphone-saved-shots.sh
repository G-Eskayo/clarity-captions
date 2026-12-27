#!/bin/bash
# #442: the iPhone side of Saved conversations' screenshot pairs, on the iPhone 17 simulator (the seal-411 emulator's
# size), named as android/emulator.sh saved names its shots. Needs a Debug simulator build of CaptionSpike (the
# -ClarityDemo* flags are compiled out of Release); see iphone-settings-shots.sh for the build line.
#   iphone-saved-shots.sh <dd>/Build/Products/Debug-iphonesimulator/CaptionSpike.app <out dir>
# The iPhone has no flag for an empty, damaged or right-to-left saved list: this writes the saved files into the
# simulator app's own folder (Library/Application Support/SavedConversations), as SavedConversationStore writes them.
set -euo pipefail
APP=${1:?CaptionSpike.app}; dir=${2:?out dir}; mkdir -p "$dir"
SIM=${SEAL_SIM:-$(xcrun simctl list devices available | sed -n 's/^ *iPhone 17 (\([0-9A-F-]*\)).*/\1/p' | head -1)}
BUNDLE=com.gileskayo.captions
xcrun simctl boot "$SIM" 2>/dev/null || true
xcrun simctl bootstatus "$SIM" -b >/dev/null
xcrun simctl status_bar "$SIM" override --time 9:41 --batteryLevel 100 --batteryState charged --wifiBars 3 --cellularMode notSupported
# A fresh install: nothing saved yet.
xcrun simctl uninstall "$SIM" $BUNDLE 2>/dev/null || true
xcrun simctl install "$SIM" "$APP"
shot() {   # shot <name> <launch args...>
  local name=$1; shift
  xcrun simctl terminate "$SIM" $BUNDLE 2>/dev/null || true
  xcrun simctl launch "$SIM" $BUNDLE -ClarityDemoStatic "$@" -ClarityDemoFont openDyslexic >/dev/null; sleep ${WAIT:-6}
  xcrun simctl io "$SIM" screenshot "$dir/$name.png" >/dev/null 2>&1; echo "$dir/$name.png"
}
saved_dir() { echo "$(xcrun simctl get_app_container "$SIM" $BUNDLE data)/Library/Application Support/SavedConversations"; }
put() {   # put <iso date> <transcript>: one saved conversation, as SavedConversationStore.swift writes it
  local id; id=$(uuidgen)
  python3 -c "import json,sys; print(json.dumps({'id':sys.argv[1],'startedAt':sys.argv[2],'savedAt':sys.argv[2],'transcript':sys.argv[3]}))" "$id" "$1" "$2" > "$(saved_dir)/$id.json"
}
FROM_CAPTIONS="-ClarityDemoPaused -ClarityDemoShow savedfromcaptions"
xcrun simctl ui "$SIM" content_size large

# The captions screen's dim: [ Save ] over [ New ]; then [ Saved ]; then cleared, with its hint.
for t in paper harbor; do shot paused-save-$t -ClarityDemoPaused -ClarityDemoTheme $t; done
WAIT=8 shot paused-saved-paper -ClarityDemoSaved -ClarityDemoTheme paper
shot paused-cleared-paper -ClarityDemoVeilCleared -ClarityDemoTheme paper

# The list: empty (fresh install, nothing saved yet), then the mock-up's three.
# (paused-saved above saved the demo conversation: clear the folder first.)
xcrun simctl terminate "$SIM" $BUNDLE 2>/dev/null || true; rm -f "$(saved_dir)"/*.json
WAIT=7 shot saved-empty-paper $FROM_CAPTIONS -ClarityDemoTheme paper
for t in paper harbor; do WAIT=7 shot saved-list-$t $FROM_CAPTIONS -ClarityDemoSavedSeed -ClarityDemoTheme $t; done
shot saved-deleteall-paper -ClarityDemoSettings -ClarityDemoSettingsPush deleteall -ClarityDemoTheme paper
for t in paper harbor; do shot conversation-$t -ClarityDemoSettings -ClarityDemoSettingsPush conversation -ClarityDemoTheme $t; done
shot conversation-cleared-paper -ClarityDemoSettings -ClarityDemoSettingsPush conversation -ClarityDemoVeilCleared -ClarityDemoTheme paper
WAIT=8 shot conversation-landscape-paper -ClarityDemoSettings -ClarityDemoSettingsPush conversation -ClarityDemoLandscape -ClarityDemoTheme paper

# A damaged file among the three (the seed above left them): the iPhone's list shows none of them.
xcrun simctl terminate "$SIM" $BUNDLE 2>/dev/null || true
printf '{"id": "cut off mid-wr' > "$(saved_dir)/$(uuidgen).json"
WAIT=7 shot saved-corrupt-paper $FROM_CAPTIONS -ClarityDemoTheme paper

# Right to left: Hebrew and Arabic words in the list (the iPhone has no flag that opens one without re-seeding).
xcrun simctl terminate "$SIM" $BUNDLE 2>/dev/null || true; rm -f "$(saved_dir)"/*.json
today() { python3 -c "import datetime as d,sys; t=d.datetime.now().astimezone().replace(hour=int(sys.argv[1]),minute=int(sys.argv[2]),second=0,microsecond=0); t=t+d.timedelta(days=int(sys.argv[3])); print(t.astimezone(d.timezone.utc).strftime('%Y-%m-%dT%H:%M:%SZ'))" "$@"; }
put "$(today 19 12 -1)" "Speaker 1: So we finally tried the new place on Fifth, Luigi's.
Speaker 2: Oh, how was it? I heard the pasta is homemade."
put "$(today 8 55 0)" "Speaker 2: It's catching every word, even from across the table.
Speaker 1: That's the idea."
put "$(today 8 56 0)" "Speaker 1: שלום, מה שלומך היום?
Speaker 2: טוב מאוד, תודה. אני קוראת הכול על המסך.
Speaker 1: مرحبا، كيف حالك؟
Speaker 2: بخير، شكرا. أستطيع قراءة كل شيء."
WAIT=7 shot saved-rtl-paper $FROM_CAPTIONS -ClarityDemoTheme paper

# The largest standard text size (xxxLarge), list and conversation.
xcrun simctl ui "$SIM" content_size extra-extra-extra-large
WAIT=7 shot saved-list-large-paper $FROM_CAPTIONS -ClarityDemoSavedSeed -ClarityDemoTheme paper
shot conversation-large-paper -ClarityDemoSettings -ClarityDemoSettingsPush conversation -ClarityDemoTheme paper
shot paused-save-large-paper -ClarityDemoPaused -ClarityDemoTheme paper
xcrun simctl ui "$SIM" content_size large
xcrun simctl terminate "$SIM" $BUNDLE 2>/dev/null || true
