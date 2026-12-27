#!/bin/bash
# Builds the test app APK with the Android SDK's own tools, like android-spike/build-apk.sh (no Gradle, nothing from
# Maven). Usage: build-apk.sh [release|debug] [fake-mail]
#   release: not debuggable (the build the numbers come from).  debug: debuggable, for run-as.
#   fake-mail: instead, build tools/fake-mail, a stand-in mail app that records what the share sheet hands it.
# Native libraries (arm64-v8a only): libSealCore.so + libc++_shared.so from build-swift.sh, and sherpa-onnx's
# libsherpa-onnx-jni.so + libonnxruntime.so. The speech pack is NOT in the APK (about 640 MB); see README.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
source "$HERE/env.sh"
mode=${1:-release}; what=${2:-app}
VERSION_NAME="${VERSION_NAME:-0.1-test341}"; VERSION_CODE="${VERSION_CODE:-1}"
if [ "$what" = fake-mail ]; then src="$HERE/tools/fake-mail"; work="$TESTAPP_OUT/apk-fake-mail"
else src="$HERE/app"; work="$TESTAPP_OUT/apk-$mode"; fi
rm -rf "$work"; mkdir -p "$work"/{classes,dex,stage/lib/arm64-v8a}
start=$(date +%s)
if [ "$what" = fake-mail ]; then kts=$(find "$src/src" -name '*.kt')
else kts=$(find "$HERE/app/src" "$HERE/app/engine" "$HERE/app/pure" "$HERE/measure/src" "$HERE/measure/android" "$HERE/third_party/sherpa-onnx-kotlin" -name '*.kt'); fi
flag=--release; [ "$mode" = debug ] && flag=--debug
dbg=false; [ "$mode" = debug ] && dbg=true
sed -e "s/DEBUGGABLE/$dbg/" -e "s/VERSION_CODE/$VERSION_CODE/" -e "s/VERSION_NAME/$VERSION_NAME/" "$src/AndroidManifest.xml" > "$work/AndroidManifest.xml"
# Resources first: aapt2 link writes R.java, which the Kotlin needs.
mkdir -p "$work/gen"
"$BUILD_TOOLS/aapt2" compile --dir "$src/res" -o "$work/res.zip"
"$BUILD_TOOLS/aapt2" link -o "$work/base.apk" -I "$ANDROID_JAR" --manifest "$work/AndroidManifest.xml" \
  --java "$work/gen" "$work/res.zip"
"$JAVA_HOME/bin/javac" -nowarn --release 17 -cp "$ANDROID_JAR" -d "$work/classes" $(find "$work/gen" -name '*.java')
kotlinc_ -cp "$ANDROID_JAR:$KOTLIN_STDLIB:$work/classes" -d "$work/classes" $kts
"$BUILD_TOOLS/d8" $flag --min-api 30 --lib "$ANDROID_JAR" --output "$work/dex" $(find "$work/classes" -name '*.class') "$KOTLIN_STDLIB"
(cd "$work/dex" && zip -q -9 "$work/base.apk" classes*.dex)
if [ "$what" != fake-mail ]; then
  cp "$TESTAPP_OUT/jniLibs/arm64-v8a/"*.so "$work/stage/lib/arm64-v8a/"
  cp "$SHERPA_JNILIBS/arm64-v8a/libsherpa-onnx-jni.so" "$SHERPA_JNILIBS/arm64-v8a/libonnxruntime.so" "$work/stage/lib/arm64-v8a/"
  # Stored, not deflated, and 16 KB aligned: what extractNativeLibs=false needs (and what Play ships).
  (cd "$work/stage" && zip -q -0 -r "$work/base.apk" lib)
fi
"$BUILD_TOOLS/zipalign" -f -P 16 4 "$work/base.apk" "$work/aligned.apk"
# The throwaway key spike #362 made. Never a real signing key.
ks="$SPIKE_ROOT/spike-test-key.jks"
"$BUILD_TOOLS/apksigner" sign --ks "$ks" --ks-pass pass:spiketest --out "$work/app.apk" "$work/aligned.apk"
echo "== apk $what $mode: $(( $(date +%s) - start ))s, $(stat -f %z "$work/app.apk") bytes: $work/app.apk"
