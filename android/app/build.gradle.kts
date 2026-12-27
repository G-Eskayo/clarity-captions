// Seal Speak for Android (#411): the captions screen. Kotlin + Jetpack Compose; the engine pieces (Parakeet through
// sherpa-onnx, the shared Swift TailCommitter/AdaptiveHop over JNI) and the measurement layer come from the #341 test
// build's folders, built from where they live.
plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.plugin.compose")
}

val testApp = "../../android-test-app"

// The English pack (#437): its id, size and delivery reach the app through BuildConfig, read from the committed pack.json.
val englishPack = "speech_parakeet_v3_int8_v1"
val englishDelivery = providers.gradleProperty("seal.englishDelivery").orElse("install-time").get()
@Suppress("UNCHECKED_CAST")
val englishBytes = (groovy.json.JsonSlurper().parse(rootProject.file("../scripts/models/packs/$englishPack.pack.json")) as Map<String, Any>)["sizeOnDisk"] as Number

// Release signing (#437, docs/android/release-signing.md): the upload key lives outside the repo and is named by
// environment variables; nothing about it is ever committed. A release build without it stops instead of signing with
// a throwaway key.
val uploadStore = providers.environmentVariable("SEAL_UPLOAD_KEYSTORE")

android {
    namespace = "com.gileskayo.seal"
    // Compose 1.13 must be compiled against Android 17 QPR1 (37.1); the app still targets 36 (targetSdk).
    compileSdk { version = release(37) { minorApiLevel = 1 } }
    defaultConfig {
        // Matches the iPhone app's bundle id (com.gileskayo.captions). Permanent once on Google Play: owner's call.
        applicationId = "com.gileskayo.captions"
        minSdk = 29          // Android 10 (plan section 2)
        targetSdk = 36       // Google Play's minimum for new apps since 2026-08-31
        // One number up for every upload to Google Play (Play refuses a repeat): -Pseal.versionCode=N.
        versionCode = providers.gradleProperty("seal.versionCode").orElse("1").get().toInt()
        versionName = "1.1.0-android.$versionCode"
        buildConfigField("String", "ENGLISH_PACK", "\"$englishPack\"")
        buildConfigField("String", "ENGLISH_DELIVERY", "\"$englishDelivery\"")
        buildConfigField("long", "ENGLISH_PACK_BYTES", "${englishBytes.toLong()}L")
        // Settings' "Test version" section (Send results), the iPhone's TestFlight-only one (#440). On for every build until
        // the store release: -Pseal.testBuild=false hides it.
        buildConfigField("boolean", "TEST_BUILD", providers.gradleProperty("seal.testBuild").orElse("true").get())
        // ADR 0034 (#346, #443): translation, face to face with it, is 1.2. Off for 1.1, as the iPhone's SEAL_TRANSLATION;
        // -Pseal.translation=true turns it on for one build. Debug demos (--es facetoface) show the split either way.
        buildConfigField("boolean", "SEAL_TRANSLATION", providers.gradleProperty("seal.translation").orElse("false").get())
        ndk { abiFilters += "arm64-v8a" }   // #362: the Swift core is built for arm64-v8a only
    }
    signingConfigs {
        if (uploadStore.isPresent) create("upload") {
            storeFile = file(uploadStore.get())
            storePassword = providers.environmentVariable("SEAL_UPLOAD_STORE_PASSWORD").orNull
            keyAlias = providers.environmentVariable("SEAL_UPLOAD_KEY_ALIAS").orElse("upload").get()
            keyPassword = providers.environmentVariable("SEAL_UPLOAD_KEY_PASSWORD").orElse(
                providers.environmentVariable("SEAL_UPLOAD_STORE_PASSWORD")).orNull
        }
    }
    buildTypes {
        // Debug builds are signed with the Android SDK's throwaway debug key. Release builds only with the upload key.
        getByName("release") { isMinifyEnabled = false; signingConfig = signingConfigs.findByName("upload") }
    }
    // The speech pack stays uncompressed inside the APKs: sherpa-onnx reads an install-time pack straight from the
    // AssetManager, and a compressed 653 MB encoder would be inflated into memory first. Play still compresses the
    // download itself.
    androidResources { noCompress += listOf("onnx") }
    assetPacks += listOf(":$englishPack")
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
    // Play Asset Delivery (#437): the speech packs come from Google Play, never a server of ours.
    implementation("com.google.android.play:asset-delivery:2.3.0")
    // asset-delivery brings an old androidx.fragment (before 1.3), whose activity results are broken; lint stops the release.
    implementation("androidx.fragment:fragment:1.9.2")
    testImplementation("junit:junit:4.13.2")
    testImplementation("org.json:json:20250517")   // pack.json in JVM tests (Android's own org.json is a stub there)
}

// A release build needs the upload key; say how, rather than build something Play would refuse.
gradle.taskGraph.whenReady {
    val release = allTasks.any { it.project == project && Regex("(bundle|assemble|package|sign)Release.*").matches(it.name) }
    if (release && !uploadStore.isPresent) throw GradleException(
        "No upload key: set SEAL_UPLOAD_KEYSTORE (and SEAL_UPLOAD_STORE_PASSWORD, SEAL_UPLOAD_KEY_ALIAS). " +
        "See docs/android/release-signing.md. Keys never go in the repo.")
}
