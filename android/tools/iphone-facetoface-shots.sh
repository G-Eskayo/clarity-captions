#!/bin/bash
# #443: the iPhone side of the face-to-face split's screenshot pairs. The split is offered only on a screen big enough
# for two halves (iPad, the unfolded Duo; FaceToFace.minimumShortSide), so this runs on the iPad mini simulator
# (1488x2266 px, 744x1133 pt at 2x), the seal-443 tablet emulator's size, named as android/emulator.sh facetoface
# names its shots. Needs a Debug simulator build with translation on (the split is 1.2, ADR 0034):
#   xcodebuild ... -configuration Debug SEAL_TRANSLATION=YES CODE_SIGNING_ALLOWED=NO build
#   iphone-facetoface-shots.sh <dd>/Build/Products/Debug-iphonesimulator/CaptionSpike.app <out dir>
set -euo pipefail
APP=${1:?CaptionSpike.app}; dir=${2:?out dir}; mkdir -p "$dir"
SIM=${SEAL_SIM:-$(xcrun simctl list devices available | sed -n 's/^ *iPad mini (A17 Pro) (\([0-9A-F-]*\)).*/\1/p' | head -1)}
BUNDLE=com.gileskayo.captions
xcrun simctl boot "$SIM" 2>/dev/null || true
xcrun simctl bootstatus "$SIM" -b >/dev/null
xcrun simctl status_bar "$SIM" override --time 9:41 --batteryLevel 100 --batteryState charged --wifiBars 3 --cellularMode notSupported
xcrun simctl uninstall "$SIM" $BUNDLE 2>/dev/null || true
xcrun simctl install "$SIM" "$APP"
# How long each step of the demo flow takes to play out and hold (runFaceToFaceFlow's pauses plus the stand-in words).
wait_for() { case $1 in choose) echo 5;; one) echo 11;; both) echo 26;; repick) echo 29;; paused) echo 35;; resumed) echo 44;; esac; }
shot() {   # shot <name> <step> <launch args...>
  local name=$1 step=$2; shift 2
  xcrun simctl terminate "$SIM" $BUNDLE 2>/dev/null || true
  xcrun simctl launch "$SIM" $BUNDLE -ClarityDemoStatic -ClarityDemoTranslate es-ES -ClarityDemoFaceToFaceUntil "$step" \
    -ClarityDemoFont openDyslexic "$@" >/dev/null
  sleep ${WAIT:-$(wait_for "$step")}
  xcrun simctl io "$SIM" screenshot "$dir/$name.png" >/dev/null 2>&1; echo "$dir/$name.png"
}
xcrun simctl ui "$SIM" content_size large
for t in paper harbor; do
  shot ftf-choose-$t choose -ClarityDemoTheme $t
  shot ftf-both-$t both -ClarityDemoTheme $t
  shot ftf-paused-$t paused -ClarityDemoTheme $t
done
shot ftf-one-paper one -ClarityDemoTheme paper
shot ftf-both-said-paper both -ClarityDemoSaidOpen -ClarityDemoTheme paper
shot ftf-repick-paper repick -ClarityDemoTheme paper
shot ftf-resumed-paper resumed -ClarityDemoTheme paper
# Stop leaves the split: back on the one-way captions, the Face to face button in the top row.
xcrun simctl terminate "$SIM" $BUNDLE 2>/dev/null || true
xcrun simctl launch "$SIM" $BUNDLE -ClarityDemoStatic -ClarityDemoTranslate es-ES -ClarityDemoFaceToFaceStopAfter both \
  -ClarityDemoFont openDyslexic -ClarityDemoTheme paper >/dev/null; sleep 28
xcrun simctl io "$SIM" screenshot "$dir/ftf-left-paper.png" >/dev/null 2>&1; echo "$dir/ftf-left-paper.png"
# No sideways pair: -ClarityDemoLandscape's requestGeometryUpdate doesn't turn the iPad simulator (checked for #443),
# and simctl can't. The split is one column either way round; Android's sideways shot stands alone.
# Right to left (the system's forced right-to-left layout, as Android's "Force RTL layout direction").
shot ftf-both-rtl-paper both -AppleTextDirection YES -NSForceRightToLeftWritingDirection YES -ClarityDemoTheme paper
# The largest standard text size (xxxLarge).
xcrun simctl ui "$SIM" content_size extra-extra-extra-large
shot ftf-both-large-paper both -ClarityDemoTheme paper
shot ftf-choose-large-paper choose -ClarityDemoTheme paper
xcrun simctl ui "$SIM" content_size large
xcrun simctl terminate "$SIM" $BUNDLE 2>/dev/null || true
