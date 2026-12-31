// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "EzTranslate",
    platforms: [.macOS(.v26)],
    targets: [
        .target(name: "EzTranslateCore"),
        .executableTarget(name: "EzTranslate", dependencies: ["EzTranslateCore"]),
        .testTarget(name: "EzTranslateCoreTests", dependencies: ["EzTranslateCore"]),
        .testTarget(name: "EzTranslateTests", dependencies: ["EzTranslate"]),
    ],
    swiftLanguageModes: [.v5]
)
