#!/bin/bash
# The whole spike from clean: every library build, every APK, the CaptionCore compile survey, and the emulator runs.
# Run it through the machine's shared test slot; ~10 minutes on an M4 Mac mini. Writes to $BUILD_OUT (see env.sh).
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
source "$HERE/env.sh"
rm -rf "$BUILD_OUT"; mkdir -p "$BUILD_OUT"
"$HERE/build-swift.sh" all static
"$HERE/build-swift.sh" all dynamic
"$HERE/build-variant-essentials.sh" all
"$HERE/build-apk.sh" release with-swift static
"$HERE/build-apk.sh" debug with-swift static
"$HERE/build-apk.sh" release no-swift
"$HERE/build-apk.sh" release with-swift dynamic
"$HERE/build-apk.sh" release with-swift essentials
python3 -I "$HERE/tools/compile_survey.py" "$BUILD_OUT/survey" "$SWIFT_SDKS" aarch64-unknown-linux-android28 > "$BUILD_OUT/survey.md"
"$HERE/run-emulator.sh" \
  release-static="$BUILD_OUT/apk-release-with-swift-static/app.apk" \
  debug-static="$BUILD_OUT/apk-debug-with-swift-static/app.apk" \
  release-dynamic="$BUILD_OUT/apk-release-with-swift-dynamic/app.apk" \
  release-essentials="$BUILD_OUT/apk-release-with-swift-essentials/app.apk"
