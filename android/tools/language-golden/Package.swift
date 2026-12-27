// swift-tools-version: 6.2
import PackageDescription

// #440: runs the shipped CaptionCore (Swift) on android/app/src/test/resources/caption-language-cases.json and writes
// caption-language-golden.json next to it. The Kotlin port's CaptionLanguageParityTest must give the same answers.
// macOS only (it uses the real Foundation, as the iPhone does); run.sh builds and runs it.
let package = Package(
    name: "LanguageGolden",
    platforms: [.macOS("26.0")],
    dependencies: [.package(path: "../../../Packages/CaptionCore")],
    targets: [
        .executableTarget(name: "language-golden", dependencies: [.product(name: "CaptionCore", package: "CaptionCore")]),
    ]
)
