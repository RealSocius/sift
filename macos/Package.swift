// swift-tools-version: 5.10
import PackageDescription

// Build through scripts/build.sh: it compiles the Rust library and generates
// the SiftBridge and sift_bridgeFFI sources this package needs.
let package = Package(
    name: "Sift",
    platforms: [.macOS(.v14)],
    targets: [
        .systemLibrary(name: "sift_bridgeFFI"),
        .target(name: "SiftBridge", dependencies: ["sift_bridgeFFI"]),
        .executableTarget(
            name: "Sift",
            dependencies: ["SiftBridge"],
            linkerSettings: [.linkedLibrary("sift_bridge"), .linkedLibrary("sqlite3")]
        ),
    ]
)
