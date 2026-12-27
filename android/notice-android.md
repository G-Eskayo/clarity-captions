# Third-Party Notices

Seal Speak for Android includes or uses the following third-party libraries, models and fonts:

## Parakeet TDT 0.6B v3 (speech model)

**License:** [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/)

**Creator:** NVIDIA ([nvidia/parakeet-tdt-0.6b-v3](https://huggingface.co/nvidia/parakeet-tdt-0.6b-v3))

**Title:** Parakeet TDT 0.6B v3 speech-recognition model

**Source:** the int8 ONNX export by k2-fsa sherpa-onnx
([csukuangfj/sherpa-onnx-nemo-parakeet-tdt-0.6b-v3-int8](https://huggingface.co/csukuangfj/sherpa-onnx-nemo-parakeet-tdt-0.6b-v3-int8),
revision `47ae16f`)

**Changes:** none. The files are delivered by Google Play as an asset pack and checked against their SHA-256 sums
before first use.

**Text of License:**

This work is licensed under the Creative Commons Attribution 4.0 International License. To view a copy of this license, visit http://creativecommons.org/licenses/by/4.0/ or send a letter to Creative Commons, PO Box 1866, Mountain View, CA 94042, USA.

You are free to:
- Share — copy and redistribute the material in any medium or format
- Adapt — remix, transform, and build upon the material for any purpose, even commercially.

Under the following terms:
- Attribution — You must give appropriate credit, provide a link to the license, and indicate if changes were made.

## sherpa-onnx

**License:** [Apache License 2.0](https://www.apache.org/licenses/LICENSE-2.0) (text below)

**Copyright:** Xiaomi Corporation and the k2-fsa contributors

**Source:** [k2-fsa/sherpa-onnx](https://github.com/k2-fsa/sherpa-onnx), release v1.13.8: the Android JNI library and
five unchanged files of its Kotlin API.

## ONNX Runtime

**License:** MIT

**Source:** [microsoft/onnxruntime](https://github.com/microsoft/onnxruntime), as shipped in sherpa-onnx v1.13.8's
Android release.

```
MIT License

Copyright (c) Microsoft Corporation

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

## Swift standard library and runtime

**License:** [Apache License 2.0 with Runtime Library Exception](https://swift.org/LICENSE.txt) (Apache text below)

**Copyright:** Apple Inc. and the Swift project authors

**Source:** [swiftlang/swift](https://github.com/swiftlang/swift), linked into Seal's own shared caption code
(`libSealCore.so`) by the Swift SDK for Android.

## LLVM libc++

**License:** [Apache License 2.0 with LLVM Exceptions](https://llvm.org/LICENSE.txt) (Apache text below)

**Source:** the Android NDK's `libc++_shared.so`.

## AndroidX, Jetpack Compose and Kotlin

**License:** [Apache License 2.0](https://www.apache.org/licenses/LICENSE-2.0) (text below)

**Copyright:** The Android Open Source Project; JetBrains s.r.o. and Kotlin Programming Language contributors

**Source:** [androidx](https://github.com/androidx/androidx) (Compose UI, Foundation, Material icons, Activity,
Fragment) and [JetBrains/kotlin](https://github.com/JetBrains/kotlin) (the Kotlin standard library).

## Play Asset Delivery

**License:** [Play Core Software Development Kit Terms of Service](https://developer.android.com/guide/playcore/license)

**Source:** Google's `com.google.android.play:asset-delivery` library, which asks Google Play for the speech packs.
