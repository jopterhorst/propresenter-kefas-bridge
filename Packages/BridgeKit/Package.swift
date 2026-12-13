// swift-tools-version: 6.0
import PackageDescription

// BridgeCore: models and pure logic (lyric extraction, chunk splitting, reconnect rules, settings).
// BridgeKit: networking (ProPresenter stream, Kefas, discovery), persistence and the bridge run loop.
let package = Package(
    name: "BridgeKit",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "BridgeCore", targets: ["BridgeCore"]),
        .library(name: "BridgeKit", targets: ["BridgeKit"]),
    ],
    targets: [
        .target(name: "BridgeCore"),
        .target(name: "BridgeKit", dependencies: ["BridgeCore"]),
        .testTarget(name: "BridgeCoreTests", dependencies: ["BridgeCore"]),
        .testTarget(name: "BridgeKitTests", dependencies: ["BridgeKit"]),
    ]
)
