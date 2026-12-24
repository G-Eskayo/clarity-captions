# Spike #362 environment. Everything big lives on the cold drive; override SPIKE_ROOT to move it.
export SPIKE_ROOT="${SPIKE_ROOT:-/Volumes/MARVIN-Cold/build-cache/android-362}"
export JAVA_HOME="${JAVA_HOME:-/opt/homebrew/opt/openjdk@21/libexec/openjdk.jdk/Contents/Home}"
export ANDROID_HOME="$SPIKE_ROOT/android-sdk"
export ANDROID_SDK_ROOT="$ANDROID_HOME"
export ANDROID_NDK_HOME="$ANDROID_HOME/ndk/27.3.13750724"
export ANDROID_AVD_HOME="$SPIKE_ROOT/avd"
export ANDROID_USER_HOME="$SPIKE_ROOT/android-user"
export GRADLE_USER_HOME="$SPIKE_ROOT/gradle"
export SWIFT_SDKS="$SPIKE_ROOT/swift-sdks"
export SWIFT_SDK_ID="swift-6.3.3-RELEASE_android"
export BUILD_OUT="$SPIKE_ROOT/out"
export BUILD_TOOLS="$ANDROID_HOME/build-tools/35.0.0"
export ANDROID_JAR="$ANDROID_HOME/platforms/android-35/android.jar"
export NDK_BIN="$ANDROID_NDK_HOME/toolchains/llvm/prebuilt/darwin-x86_64/bin"
# The Swift SDK for Android needs the swift.org open-source toolchain of exactly its version, not Xcode's
# ("compiled module was created by an older version of the compiler"). Expanded from swift.org's .pkg, not installed.
export SWIFT_TOOLCHAIN="${SWIFT_TOOLCHAIN:-$SPIKE_ROOT/swift-6.3.3-RELEASE.xctoolchain}"
export PATH="$SWIFT_TOOLCHAIN/usr/bin:$PATH"
