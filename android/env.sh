# Seal Speak Android (#411). Source before ./gradlew: keeps Gradle's caches, the SDK and the emulator on the cold drive
# (the Mac mini's system disk has ~14 GB free). Reuses the #362 spike's SDK and the #341 test build's inputs.
HERE_ANDROID="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$HERE_ANDROID/../android-test-app/env.sh"
export SEAL_ANDROID_ROOT="${SEAL_ANDROID_ROOT:-/Volumes/MARVIN-Cold/build-cache/android-411}"
export GRADLE_USER_HOME="$SEAL_ANDROID_ROOT/gradle-home"
# libSealCore.so + libc++_shared.so (android-test-app/build-swift.sh) and sherpa-onnx's two libraries.
export SEAL_SWIFT_JNILIBS="${SEAL_SWIFT_JNILIBS:-$TESTAPP_OUT/jniLibs}"
export SEAL_SHERPA_JNILIBS="${SEAL_SHERPA_JNILIBS:-$SHERPA_JNILIBS}"
