# Seal Speak Android test app (#341). Reuses spike #362's toolchain (Swift SDK for Android, NDK, Android SDK, emulator)
# and adds this app's own cache. Everything big lives on the cold drive; override TESTAPP_ROOT to move it.
HERE_ENV="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$HERE_ENV/../android-spike/env.sh"
export TESTAPP_ROOT="${TESTAPP_ROOT:-/Volumes/MARVIN-Cold/build-cache/android-341}"
export TESTAPP_OUT="$TESTAPP_ROOT/out"
# sherpa-onnx 1.13.8 Android release (jniLibs) and the Parakeet v3 int8 pack (sherpa-onnx-nemo-parakeet-tdt-0.6b-v3-int8).
export SHERPA_JNILIBS="${SHERPA_JNILIBS:-$TESTAPP_ROOT/downloads/x/jniLibs}"
export PARAKEET_PACK="${PARAKEET_PACK:-/Volumes/MARVIN-Cold/cache/seal-engines/europe/models/sherpa-onnx-nemo-parakeet-tdt-0.6b-v3-int8}"
export JUNIT_JARS="$TESTAPP_ROOT/jars/junit-4.13.2.jar:$TESTAPP_ROOT/jars/hamcrest-core-1.3.jar"
GL=/opt/homebrew/opt/gradle/libexec/lib
export KOTLINC_CP="$GL/kotlin-compiler-embeddable-2.4.0.jar:$GL/kotlin-stdlib-2.4.0.jar:$GL/kotlin-script-runtime-2.4.0.jar:$GL/kotlin-reflect-2.4.0.jar:$GL/kotlinx-coroutines-core-jvm-1.10.2.jar:$GL/annotations-24.0.1.jar"
export KOTLIN_STDLIB="$GL/kotlin-stdlib-2.4.0.jar"
kotlinc_() { "$JAVA_HOME/bin/java" -cp "$KOTLINC_CP" org.jetbrains.kotlin.cli.jvm.K2JVMCompiler -no-stdlib -no-reflect -jvm-target 17 "$@"; }
