// swift-tools-version: 6.2
import PackageDescription

// Engine accuracy test (#145). A tool package, never referenced by the app project: WhisperKit and the engine
// runner stay out of the shipping target. CaptionCore is used only for SpeechModelInstaller (the app's own
// AssetInventory path for Apple's en-US speech model).
let package = Package(
    name: "EngineEval",
    platforms: [.macOS("26.0")],
    products: [
        .executable(name: "engine-eval", targets: ["engine-eval"]),
        // Translation comparison test (#159): Apple's Translation framework, no other dependencies.
        .executable(name: "translation-eval", targets: ["translation-eval"]),
    ],
    dependencies: [
        .package(path: "../CaptionCore"),
        // What the app ran on until #340, kept here to compare our own hosts with.
        .package(url: "https://github.com/FluidInference/FluidAudio.git", exact: "0.17.5"),
        .package(url: "https://github.com/argmaxinc/argmax-oss-swift.git", from: "1.1.1"),
    ],
    targets: [
        // Pure: manifest, result lines, resume, status. No engine dependencies, fast tests.
        .target(name: "EngineEvalKit"),
        .target(
            name: "EngineEvalEngines",
            dependencies: [
                "EngineEvalKit",
                .product(name: "CaptionCore", package: "CaptionCore"),
                .product(name: "FluidAudio", package: "FluidAudio"),
                .product(name: "WhisperKit", package: "argmax-oss-swift"),
            ],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .executableTarget(
            name: "engine-eval",
            dependencies: ["EngineEvalKit", "EngineEvalEngines"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .executableTarget(name: "translation-eval", dependencies: ["EngineEvalKit"]),
        .testTarget(name: "EngineEvalKitTests", dependencies: ["EngineEvalKit"]),
        // Opt-in (CAPTION_ENGINE_EVAL=1), like the comparisons with FluidAudio beside it (#340).
        .testTarget(
            name: "EngineEvalEnginesTests",
            dependencies: ["EngineEvalKit", "EngineEvalEngines", .product(name: "CaptionCore", package: "CaptionCore"),
                           .product(name: "FluidAudio", package: "FluidAudio")],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
    ]
)
