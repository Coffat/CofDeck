// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "CofDeckMac",
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "CofDeckCore", targets: ["CofDeckCore"]),
        .executable(name: "CofDeckMac", targets: ["CofDeckMac"]),
        .executable(name: "CofDeckSelfTest", targets: ["CofDeckSelfTest"]),
    ],
    targets: [
        .target(name: "CofDeckCore"),
        .executableTarget(name: "CofDeckMac", dependencies: ["CofDeckCore"]),
        .executableTarget(name: "CofDeckSelfTest", dependencies: ["CofDeckCore"]),
        .testTarget(name: "CofDeckCoreTests", dependencies: ["CofDeckCore"]),
    ]
)
