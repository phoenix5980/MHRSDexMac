// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "MHRSDexMac",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "MHRSDexMac", targets: ["MHRSDexMac"])],
    targets: [
        .target(name: "DexCore", linkerSettings: [.linkedLibrary("sqlite3")]),
        .executableTarget(name: "MHRSDexMac", dependencies: ["DexCore"]),
        .testTarget(name: "DexCoreTests", dependencies: ["DexCore"])
    ]
)
