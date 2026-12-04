// swift-tools-version: 6.0
import PackageDescription
let package = Package(
    name: "TingJian", platforms: [.macOS(.v14)],
    products: [.executable(name: "TingJian", targets: ["TingJian"])],
    targets: [
        .target(name: "TranscriptCore"),
        .executableTarget(name: "TingJian", dependencies: ["TranscriptCore"]),
        .testTarget(name: "TranscriptCoreTests", dependencies: ["TranscriptCore"])
    ], swiftLanguageModes: [.v5]
)
