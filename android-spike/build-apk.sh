#!/bin/bash
# Builds the Kotlin test app with the SDK's own tools (no Gradle, so nothing beyond the Android SDK and the Kotlin
# compiler that ships inside Homebrew's Gradle is needed). Usage: build-apk.sh release|debug [with-swift|no-swift]
#   release: not debuggable, d8 --release, signed with a throwaway local key.  debug: debuggable, d8 --debug.
#   no-swift: the same app without lib/ (for measuring what the Swift libraries add).
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
source "$HERE/env.sh"
mode=${1:-release}; libs=${2:-with-swift}
work="$BUILD_OUT/apk-$mode-$libs-${3:-static}"; rm -rf "$work"; mkdir -p "$work"/{classes,dex,res}
GL=/opt/homebrew/opt/gradle/libexec/lib
KCP="$GL/kotlin-compiler-embeddable-2.4.0.jar:$GL/kotlin-stdlib-2.4.0.jar:$GL/kotlin-script-runtime-2.4.0.jar:$GL/kotlin-reflect-2.4.0.jar:$GL/kotlinx-coroutines-core-jvm-1.10.2.jar:$GL/annotations-24.0.1.jar"
STDLIB="$GL/kotlin-stdlib-2.4.0.jar"
start=$(date +%s)
"$JAVA_HOME/bin/java" -cp "$KCP" org.jetbrains.kotlin.cli.jvm.K2JVMCompiler -no-stdlib -no-reflect -jvm-target 17 \
  -cp "$ANDROID_JAR:$STDLIB" -d "$work/classes" $(find "$HERE/app/src" -name '*.kt')
flag=--release; [ "$mode" = debug ] && flag=--debug
"$BUILD_TOOLS/d8" $flag --min-api 28 --lib "$ANDROID_JAR" --output "$work/dex" \
  $(find "$work/classes" -name '*.class') "$STDLIB"
dbg=false; [ "$mode" = debug ] && dbg=true
sed "s/DEBUGGABLE/$dbg/" "$HERE/app/AndroidManifest.xml" > "$work/AndroidManifest.xml"
"$BUILD_TOOLS/aapt2" compile --dir "$HERE/app/res" -o "$work/res.zip"
mkdir -p "$work/assets"; cp "$HERE/fixtures/scenarios.json" "$work/assets/"
"$BUILD_TOOLS/aapt2" link -o "$work/base.apk" -I "$ANDROID_JAR" --manifest "$work/AndroidManifest.xml" \
  -A "$work/assets" "$work/res.zip"
(cd "$work/dex" && zip -q -9 "$work/base.apk" classes*.dex)
if [ "$libs" = with-swift ]; then
  mkdir -p "$work/stage/lib"; cp -R "$BUILD_OUT/jniLibs-${3:-static}/"* "$work/stage/lib/"
  # Stored, not deflated, and 16 KB aligned: what extractNativeLibs=false needs (and what Play ships).
  (cd "$work/stage" && zip -q -0 -r "$work/base.apk" lib)
fi
"$BUILD_TOOLS/zipalign" -f -P 16 4 "$work/base.apk" "$work/aligned.apk"
ks="$SPIKE_ROOT/spike-test-key.jks"
[ -f "$ks" ] || "$JAVA_HOME/bin/keytool" -genkeypair -keystore "$ks" -storepass spiketest -keypass spiketest \
  -alias spike -keyalg RSA -keysize 2048 -validity 3650 -dname "CN=Seal spike test key" >/dev/null 2>&1
"$BUILD_TOOLS/apksigner" sign --ks "$ks" --ks-pass pass:spiketest --out "$work/app.apk" "$work/aligned.apk"
echo "== apk $mode $libs: $(( $(date +%s) - start ))s, $(stat -f %z "$work/app.apk") bytes: $work/app.apk"
