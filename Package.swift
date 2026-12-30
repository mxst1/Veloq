// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "VeloqCore",
    platforms: [.macOS(.v13), .iOS(.v17)],
    products: [.library(name: "VeloqCore", targets: ["VeloqCore"])],
    targets: [
        .target(name: "VeloqCore", path: "Veloq/Core"),
        .testTarget(name: "VeloqCoreTests", dependencies: ["VeloqCore"], path: "Tests/Core")
    ]
)

