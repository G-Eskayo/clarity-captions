#!/bin/bash
# The size variant: TailCommitter and the harness on Foundation Essentials only (no ICU), via
# variants/foundation-essentials.patch on a copy of the package (the shared file in Packages/ is not touched).
# Output: $BUILD_OUT/jniLibs-essentials/<abi>/. Then: build-apk.sh release with-swift essentials
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
source "$HERE/env.sh"
copy="$BUILD_OUT/variant-essentials-src"
rm -rf "$copy"; mkdir -p "$copy/android-spike" "$copy/Packages/CaptionCore/Sources/CaptionCore"
cp -R "$HERE/swift" "$copy/android-spike/"
cp "$HERE/../Packages/CaptionCore/Sources/CaptionCore/TailCommitter.swift" "$copy/Packages/CaptionCore/Sources/CaptionCore/"
(cd "$copy" && patch -s -p1 < "$HERE/variants/foundation-essentials.patch")
rm "$copy/android-spike/swift/Sources/CaptionCoreSlice/TailCommitter.swift"
cp "$copy/Packages/CaptionCore/Sources/CaptionCore/TailCommitter.swift" "$copy/android-spike/swift/Sources/CaptionCoreSlice/"
SPIKE_PACKAGE="$copy/android-spike/swift" SPIKE_LIBS_NAME=jniLibs-essentials "$HERE/build-swift.sh" "${1:-all}" static
