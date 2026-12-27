#!/bin/bash
# Cross-compiles libSealCore.so (CaptionCore's TailCommitter + AdaptiveHop + the JNI glue) for arm64-v8a, release,
# on Foundation Essentials with the Swift runtime linked in: the variant the owner chose in #362.
# The shared TailCommitter.swift is not edited: like android-spike/build-variant-essentials.sh, this patches a copy
# with android-spike/variants/foundation-essentials.patch. Output: $TESTAPP_OUT/jniLibs/arm64-v8a/.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
source "$HERE/env.sh"
REPO="$(cd "$HERE/.." && pwd)"
abi=arm64-v8a; triple=aarch64-unknown-linux-android28; arch=aarch64
stage="$TESTAPP_OUT/swift-src"; rm -rf "$stage"; mkdir -p "$stage/tree/Packages/CaptionCore/Sources/CaptionCore"
# 1. The spike's patch applies to its own tree layout; stage that, patch, and take the two shared files from it.
cp -R "$REPO/android-spike/swift" "$stage/tree/android-spike-swift"; mkdir -p "$stage/tree/android-spike"
mv "$stage/tree/android-spike-swift" "$stage/tree/android-spike/swift"
cp "$REPO/Packages/CaptionCore/Sources/CaptionCore/TailCommitter.swift" "$stage/tree/Packages/CaptionCore/Sources/CaptionCore/"
rm "$stage/tree/android-spike/swift/Sources/CaptionCoreSlice/TailCommitter.swift"
(cd "$stage/tree" && patch -s -p1 < "$REPO/android-spike/variants/foundation-essentials.patch")
# 2. This package, with real files in place of the symlinks.
cp -RL "$HERE/swift" "$stage/pkg"
cp "$stage/tree/Packages/CaptionCore/Sources/CaptionCore/TailCommitter.swift" "$stage/pkg/Sources/CaptionCoreSlice/TailCommitter.swift"
cp "$stage/tree/android-spike/swift/Sources/CaptionCoreSlice/AndroidShims.swift" "$stage/pkg/Sources/CaptionCoreSlice/AndroidShims.swift"
res="$SWIFT_SDKS/$SWIFT_SDK_ID.artifactbundle/swift-android/swift-resources/usr/lib"
flags=(--static-swift-stdlib -Xswiftc -static-stdlib -Xswiftc -resource-dir -Xswiftc "$res/swift_static-$arch"
  -Xlinker -L"$res/swift_static-$arch/android" -Xlinker --gc-sections -Xlinker -ldispatch -Xlinker -lBlocksRuntime)
scratch="$TESTAPP_OUT/swiftpm-$abi"
start=$(date +%s)
swift build --package-path "$stage/pkg" --scratch-path "$scratch" --swift-sdks-path "$SWIFT_SDKS" \
  --swift-sdk "$triple" -c release --product SealCore "${flags[@]}"
dest="$TESTAPP_OUT/jniLibs/$abi"; rm -rf "$dest"; mkdir -p "$dest"
cp "$scratch/$triple/release/libSealCore.so" "$dest/"
cp "$ANDROID_NDK_HOME/toolchains/llvm/prebuilt/darwin-x86_64/sysroot/usr/lib/$arch-linux-android/libc++_shared.so" "$dest/"
for so in "$dest"/*.so; do "$NDK_BIN/llvm-strip" --strip-unneeded "$so"; done
needed=$("$NDK_BIN/llvm-readelf" -d "$dest/libSealCore.so" | sed -n 's/.*Shared library: \[\(.*\)\]/\1/p' | tr '\n' ' ')
case " $needed " in *" libFoundation"*|*"libicu"*) echo "libSealCore.so links full Foundation/ICU: $needed"; exit 1;; esac
echo "== libSealCore.so $abi: $(( $(date +%s) - start ))s, $(stat -f %z "$dest/libSealCore.so") bytes; NEEDED: $needed"
