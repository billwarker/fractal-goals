// swift-tools-version: 6.0
// The iPhone app's code, apart from the app target itself (apple/App). Everything here builds and
// tests on a Mac with `swift test`, so most of the app is checked without Xcode or a simulator.
import PackageDescription

let strict: [SwiftSetting] = [.enableUpcomingFeature("ExistentialAny")]

let package = Package(
    name: "FractalKit",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [
        .library(name: "FractalUI", targets: ["FractalUI"]),
        .library(name: "FractalFeatures", targets: ["FractalFeatures"]),
        .library(name: "FractalSync", targets: ["FractalSync"]),
    ],
    dependencies: [
        .package(url: "https://github.com/groue/GRDB.swift", exact: "7.11.1"),
        .package(url: "https://github.com/apple/swift-openapi-runtime", exact: "1.12.0"),
    ],
    targets: [
        // Types generated from docs/api/openapi.json (apple/scripts/generate-api.sh), and the HTTP client.
        .target(
            name: "FractalAPI",
            dependencies: [.product(name: "OpenAPIRuntime", package: "swift-openapi-runtime")],
            swiftSettings: strict
        ),
        // Pure rules ported from the server and web, each tested over its tests/fixtures case file.
        .target(name: "FractalDomain", dependencies: ["FractalAPI"], swiftSettings: strict),
        // Sign-in, the record mirror, the feed puller and the queue of unsent changes.
        .target(
            name: "FractalSync",
            dependencies: ["FractalAPI", "FractalDomain", .product(name: "GRDB", package: "GRDB.swift")],
            swiftSettings: strict
        ),
        // Colours and type from client/src/design-tokens.css.
        .target(name: "FractalDesign", resources: [.process("Tokens.json"), .process("GoalIcons.json"), .process("GoalIconCatalog.json"), .copy("Fonts"), .copy("Providers")], swiftSettings: strict),
        // What each screen shows and does, without SwiftUI, so it is tested here.
        .target(name: "FractalFeatures", dependencies: ["FractalSync", "FractalDomain", "FractalDesign"], swiftSettings: strict),
        .target(name: "FractalUI", dependencies: ["FractalFeatures", "FractalDesign"], swiftSettings: strict),
        .testTarget(name: "FractalAPITests", dependencies: ["FractalAPI"], swiftSettings: strict),
        .testTarget(name: "FractalDomainTests", dependencies: ["FractalDomain"], swiftSettings: strict),
        .testTarget(name: "FractalSyncTests", dependencies: ["FractalSync"], swiftSettings: strict),
        .testTarget(name: "FractalFeaturesTests", dependencies: ["FractalFeatures", "FractalDesign"], swiftSettings: strict),
        .testTarget(name: "FractalUITests", dependencies: ["FractalUI"], swiftSettings: strict),
        .testTarget(name: "FractalDesignTests", dependencies: ["FractalDesign"], swiftSettings: strict),
    ]
)
