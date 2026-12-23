#!/bin/bash
# Cross-compiles libSealJNI.so (TailCommitter + harness + JNI glue) for Android, release.
# Usage: build-swift.sh [arm64-v8a|x86_64|all] [static|dynamic]   (defaults: all static)
#   static:  the Swift runtime and Foundation linked into libSealJNI.so (one .so per ABI, plus libc++_shared.so).
#   dynamic: libSealJNI.so plus the SDK's runtime .so files it needs, copied next to it.
# Note: SwiftPM's --static-swift-stdlib only applies to executables; a .so needs -static-stdlib passed to swiftc.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
source "$HERE/env.sh"
which=${1:-all}; link=${2:-static}
pkg="${SPIKE_PACKAGE:-$HERE/swift}"        # build-variant-essentials.sh points this at a patched copy
name="${SPIKE_LIBS_NAME:-jniLibs-$link}"
for abi in arm64-v8a x86_64; do
  [ "$which" = all ] || [ "$which" = "$abi" ] || continue
  case $abi in arm64-v8a) triple=aarch64-unknown-linux-android28;; x86_64) triple=x86_64-unknown-linux-android28;; esac
  arch=${triple%%-*}
  res="$SWIFT_SDKS/$SWIFT_SDK_ID.artifactbundle/swift-android/swift-resources/usr/lib"
  scratch="$BUILD_OUT/swiftpm-$abi-$name"
  if [ "$link" = static ]; then
    # Foundation's own static pieces (libCoreFoundation.a, lib_FoundationCShims.a, ...) sit next to libswiftCore.a
    # but the driver doesn't search there by itself; and for a .so it looks for static-stdlib-args.lnk in the dynamic
    # resource dir unless told to use the static one. Foundation Essentials alone doesn't pull in libdispatch, so name it.
    flags=(--static-swift-stdlib -Xswiftc -static-stdlib -Xswiftc -resource-dir -Xswiftc "$res/swift_static-$arch" -Xlinker -L"$res/swift_static-$arch/android" -Xlinker --gc-sections -Xlinker -ldispatch -Xlinker -lBlocksRuntime)
  else
    flags=()
  fi
  start=$(date +%s)
  swift build --package-path "$pkg" --scratch-path "$scratch" --swift-sdks-path "$SWIFT_SDKS" \
    --swift-sdk "$triple" -c release --product SealJNI ${flags[@]+"${flags[@]}"}
  secs=$(( $(date +%s) - start ))
  dest="$BUILD_OUT/$name/$abi"; rm -rf "$dest"; mkdir -p "$dest"
  cp "$scratch/$triple/release/libSealJNI.so" "$dest/"
  # Copy every runtime .so the library needs, transitively, from the SDK (dynamic) and the NDK (libc++_shared).
  queue=("$dest/libSealJNI.so")
  while [ ${#queue[@]} -gt 0 ]; do
    f=${queue[0]}; queue=("${queue[@]:1}")
    for need in $("$NDK_BIN/llvm-readelf" -d "$f" | sed -n 's/.*Shared library: \[\(.*\)\]/\1/p'); do
      [ -f "$dest/$need" ] && continue
      src=""
      [ -f "$res/swift-$arch/android/$need" ] && src="$res/swift-$arch/android/$need"
      [ "$need" = libc++_shared.so ] && src="$ANDROID_NDK_HOME/toolchains/llvm/prebuilt/darwin-x86_64/sysroot/usr/lib/$arch-linux-android/libc++_shared.so"
      [ -n "$src" ] || continue   # a system library (libc, libm, libdl, liblog, ...)
      cp "$src" "$dest/"; queue+=("$dest/$need")
    done
  done
  for so in "$dest"/*.so; do "$NDK_BIN/llvm-strip" --strip-unneeded "$so"; done
  echo "== $abi $link: build ${secs}s, $(du -sk "$dest" | cut -f1) KB in $(ls "$dest" | wc -l | tr -d ' ') files"
  ls -l "$dest" | awk 'NR>1 {print "   ", $5, $9}'
  echo "   NEEDED by libSealJNI.so: $("$NDK_BIN/llvm-readelf" -d "$dest/libSealJNI.so" | sed -n 's/.*Shared library: \[\(.*\)\]/\1/p' | tr '\n' ' ')"
done
