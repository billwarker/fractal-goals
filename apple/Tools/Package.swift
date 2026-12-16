// swift-tools-version: 6.0
// Build-time tools for the iPhone app, pinned here so every machine generates the same code.
import PackageDescription

let package = Package(
    name: "FractalTools",
    platforms: [.macOS(.v15)],
    dependencies: [
        .package(url: "https://github.com/apple/swift-openapi-generator", exact: "1.10.3"),
        .package(url: "https://github.com/yonaskolb/XcodeGen", exact: "2.48.0"),
    ]
)
