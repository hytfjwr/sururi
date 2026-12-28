// swift-tools-version: 6.0
import PackageDescription

// The engine is built by tools/build-engine.sh before this package.
let engine = "\(Context.packageDirectory)/../build/engine"

let package = Package(
    name: "Sururi",
    platforms: [.macOS(.v15)],
    targets: [
        .target(
            name: "SururiEngine",
            swiftSettings: [.unsafeFlags(["-I", engine])],
            linkerSettings: [.unsafeFlags(["-L", engine, "-lsururi"])]
        ),
        .target(
            name: "SururiCore", dependencies: ["SururiEngine"],
            swiftSettings: [.unsafeFlags(["-I", engine])]
        ),
        .target(
            name: "SururiStore", dependencies: ["SururiEngine"],
            swiftSettings: [.unsafeFlags(["-I", engine])]
        ),
        .target(
            name: "SururiUI", dependencies: ["SururiCore", "SururiStore"],
            swiftSettings: [.unsafeFlags(["-I", engine])]
        ),
        .executableTarget(
            name: "Sururi", dependencies: ["SururiCore", "SururiStore", "SururiUI"],
            swiftSettings: [.unsafeFlags(["-I", engine])]
        ),
        .executableTarget(
            name: "Meter", dependencies: ["SururiEngine", "SururiCore", "SururiStore", "SururiUI"],
            swiftSettings: [.unsafeFlags(["-I", engine])]
        ),
        // Uses what is internal in SururiUI, so it is built for debugging only.
        .executableTarget(
            name: "Demo", dependencies: ["SururiEngine", "SururiCore", "SururiStore", "SururiUI"],
            swiftSettings: [.unsafeFlags(["-I", engine, "-O"])]
        ),
        .testTarget(
            name: "SururiEngineTests", dependencies: ["SururiEngine"],
            swiftSettings: [.unsafeFlags(["-I", engine])]
        ),
        .testTarget(
            name: "SururiCoreTests", dependencies: ["SururiEngine", "SururiCore"],
            swiftSettings: [.unsafeFlags(["-I", engine])]
        ),
        .testTarget(
            name: "SururiStoreTests", dependencies: ["SururiStore"], exclude: ["Fixtures"],
            swiftSettings: [.unsafeFlags(["-I", engine])]
        ),
        .testTarget(
            name: "SururiUITests", dependencies: ["SururiCore", "SururiStore", "SururiUI"],
            swiftSettings: [.unsafeFlags(["-I", engine])]
        ),
    ]
)
