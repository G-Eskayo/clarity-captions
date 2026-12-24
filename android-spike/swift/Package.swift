// swift-tools-version: 6.2
import PackageDescription

// Spike #362: CaptionCore's TailCommitter, unchanged (Sources/CaptionCoreSlice is a symlink to the one copy in
// Packages/CaptionCore), built for the Mac and for Android, and called from Kotlin through JNI (SealJNI).
let package = Package(
    name: "AndroidSpike",
    platforms: [.macOS("26.0")],
    products: [
        .library(name: "SealJNI", type: .dynamic, targets: ["SealJNI"]),
        .executable(name: "spike-cli", targets: ["SpikeCLI"]),
    ],
    targets: [
        .target(name: "CaptionCoreSlice", swiftSettings: [.swiftLanguageMode(.v5)]),
        .target(name: "SpikeHarness", dependencies: ["CaptionCoreSlice"]),
        .executableTarget(name: "SpikeCLI", dependencies: ["SpikeHarness"]),
        .target(name: "CJNI"),
        .target(name: "SealJNI", dependencies: ["SpikeHarness", "CJNI"]),
    ]
)
