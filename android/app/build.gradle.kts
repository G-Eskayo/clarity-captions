// Seal Speak for Android (#411): the captions screen. Kotlin + Jetpack Compose; the engine pieces (Parakeet through
// sherpa-onnx, the shared Swift TailCommitter/AdaptiveHop over JNI) and the measurement layer come from the #341 test
// build's folders, built from where they live.
plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.plugin.compose")
}

val testApp = "../../android-test-app"

android {
    namespace = "com.gileskayo.seal"
    // Compose 1.13 must be compiled against Android 17 QPR1 (37.1); the app still targets 36 (targetSdk).
    compileSdk { version = release(37) { minorApiLevel = 1 } }
    defaultConfig {
        // Matches the iPhone app's bundle id (com.gileskayo.captions). Permanent once on Google Play: owner's call.
        applicationId = "com.gileskayo.captions"
        minSdk = 29          // Android 10 (plan section 2)
        targetSdk = 36       // Google Play's minimum for new apps since 2026-08-31
        versionCode = 1
        versionName = "1.1.0-android.1"
        ndk { abiFilters += "arm64-v8a" }   // #362: the Swift core is built for arm64-v8a only
    }
    buildTypes {
        // Debug builds are signed with the Android SDK's throwaway debug key; no real signing key exists here.
        getByName("release") { isMinifyEnabled = false; signingConfig = signingConfigs.getByName("debug") }
    }
    compileOptions { sourceCompatibility = JavaVersion.VERSION_17; targetCompatibility = JavaVersion.VERSION_17 }
    buildFeatures { compose = true; buildConfig = true }
    packaging { jniLibs { useLegacyPackaging = false } }
    sourceSets {
        getByName("main") {
            kotlin.directories.addAll(listOf("$testApp/app/engine", "$testApp/app/pure", "$testApp/third_party/sherpa-onnx-kotlin"))
            jniLibs.directories.add("build/native/jniLibs")
        }
        getByName("test").kotlin.directories.addAll(listOf("$testApp/app/test"))
    }
    testOptions { unitTests.isReturnDefaultValues = true }
}

// The native libraries are built outside Gradle (android-test-app/build-swift.sh; sherpa-onnx's release tarball) and
// copied in here. env.sh says where they are; a missing one fails the build with what to run, never a silent APK
// without its engine.
val copyNativeLibs = tasks.register<Copy>("copyNativeLibs") {
    val swift = providers.environmentVariable("SEAL_SWIFT_JNILIBS")
        .orElse("/Volumes/MARVIN-Cold/build-cache/android-341/out/jniLibs").get()
    val sherpa = providers.environmentVariable("SEAL_SHERPA_JNILIBS")
        .orElse("/Volumes/MARVIN-Cold/build-cache/android-341/downloads/x/jniLibs").get()
    val need = listOf("$swift/arm64-v8a/libSealCore.so", "$swift/arm64-v8a/libc++_shared.so",
        "$sherpa/arm64-v8a/libsherpa-onnx-jni.so", "$sherpa/arm64-v8a/libonnxruntime.so")
    doFirst {
        val missing = need.filterNot { file(it).isFile }
        if (missing.isNotEmpty()) throw GradleException(
            "Native libraries missing: ${missing.joinToString()}. Run android-test-app/build-swift.sh and unpack " +
            "sherpa-onnx-v1.13.8-android.tar.bz2 (see android/README.md), or set SEAL_SWIFT_JNILIBS / SEAL_SHERPA_JNILIBS.")
    }
    from(need)
    into("build/native/jniLibs/arm64-v8a")
}
tasks.named("preBuild") { dependsOn(copyNativeLibs) }

dependencies {
    implementation(project(":measure"))
    val bom = platform("androidx.compose:compose-bom:2026.12.00")
    implementation(bom)
    implementation("androidx.compose.ui:ui")
    implementation("androidx.compose.foundation:foundation")
    implementation("androidx.compose.material:material-icons-core")
    implementation("androidx.compose.ui:ui-tooling-preview")
    debugImplementation("androidx.compose.ui:ui-tooling")
    implementation("androidx.activity:activity-compose:1.13.1")
    testImplementation("junit:junit:4.13.2")
}
