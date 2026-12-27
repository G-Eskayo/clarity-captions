// The measurement layer from the #341 test build, built from where it lives (android-test-app/measure), not copied:
// both apps measure every conversation with the same code.
plugins { id("com.android.library") }

android {
    namespace = "com.gileskayo.seal.measure"
    // Compose 1.13 must be compiled against Android 17 QPR1 (37.1); the app still targets 36 (targetSdk).
    compileSdk { version = release(37) { minorApiLevel = 1 } }
    defaultConfig { minSdk = 29 }
    compileOptions { sourceCompatibility = JavaVersion.VERSION_17; targetCompatibility = JavaVersion.VERSION_17 }
    sourceSets {
        getByName("main").kotlin.directories.addAll(listOf("../../android-test-app/measure/src", "../../android-test-app/measure/android"))
        getByName("test").kotlin.directories.addAll(listOf("../../android-test-app/measure/test"))
    }
}

dependencies {
    testImplementation("junit:junit:4.13.2")
}
