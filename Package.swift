// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "DragLingo",
    platforms: [.macOS(.v26)],
    targets: [
        .target(name: "DragLingoCore"),
        .executableTarget(name: "DragLingo", dependencies: ["DragLingoCore"]),
        .testTarget(name: "DragLingoCoreTests", dependencies: ["DragLingoCore"]),
        .testTarget(name: "DragLingoTests", dependencies: ["DragLingo"]),
    ],
    swiftLanguageModes: [.v5]
)
