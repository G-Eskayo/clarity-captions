plugins {
    id("com.android.application")
}

android {
    namespace = "com.gileskayo.eval.onnx"
    compileSdk = 35

    defaultConfig {
        applicationId = "com.gileskayo.eval.onnx"
        minSdk = 26
        targetSdk = 35
        versionCode = 1
        versionName = "1"
    }

    buildTypes {
        release {
            isMinifyEnabled = false
            isDebuggable = true
            signingConfig = signingConfigs.getByName("debug")
        }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
}

dependencies {
    // ONNX Runtime for Android (#341 requirement)
    implementation("com.microsoft.onnxruntime:onnxruntime-android:1.19.0")

    // JSON parsing (included in Android, explicit for clarity)
    implementation("org.json:json:20231013")

    // Unit test dependencies (JVM, no Android context needed)
    testImplementation("junit:junit:4.13.2")

    // Android instrumented test dependencies
    androidTestImplementation("androidx.test:runner:1.6.1")
    androidTestImplementation("androidx.test.ext:junit:1.1.5")
    androidTestImplementation("androidx.test.espresso:espresso-core:3.5.1")
}
