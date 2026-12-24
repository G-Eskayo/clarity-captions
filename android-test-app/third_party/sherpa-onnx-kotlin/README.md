# sherpa-onnx Kotlin API (vendored)

Unchanged copies of five files from [k2-fsa/sherpa-onnx](https://github.com/k2-fsa/sherpa-onnx) at tag `v1.13.8`,
`sherpa-onnx/kotlin-api/`: `OfflineRecognizer.kt`, `OfflineStream.kt`, `FeatureConfig.kt`, `HomophoneReplacerConfig.kt`,
`QnnConfig.kt`. They are the Kotlin side of `libsherpa-onnx-jni.so` from the same release
(`sherpa-onnx-v1.13.8-android.tar.bz2`), whose JNI code reads these classes' fields by name, so the versions must
match. Licence: Apache License 2.0 (sherpa-onnx's `LICENSE`). The native libraries are not in the repo; `env.sh`
says where the build looks for them.
