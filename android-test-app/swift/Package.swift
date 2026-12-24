// swift-tools-version: 6.2
import PackageDescription

// Seal Speak's Android test app (#341): the live-caption decision logic Android shares with the Mac and iPhone.
// Sources/CaptionCoreSlice holds symlinks, never copies: TailCommitter.swift is the shipped file in
// Packages/CaptionCore, AndroidShims.swift is spike #362's one shim. LiveCaptions wraps a committer behind a handle
// with a plain byte format so JNI stays thin; SealCoreJNI is the JNI glue, built as libSealCore.so.
let package = Package(
    name: "SealAndroidCore",
    platforms: [.macOS("26.0")],
    products: [
        .library(name: "SealCore", type: .dynamic, targets: ["SealCoreJNI"]),
    ],
    targets: [
        .target(name: "CaptionCoreSlice", swiftSettings: [.swiftLanguageMode(.v5)]),
        .target(name: "LiveCaptions", dependencies: ["CaptionCoreSlice"]),
        .target(name: "CJNI"),
        .target(name: "SealCoreJNI", dependencies: ["LiveCaptions", "CJNI"]),
        .testTarget(name: "LiveCaptionsTests", dependencies: ["LiveCaptions", "CaptionCoreSlice"]),
    ]
)
