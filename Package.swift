// swift-tools-version:5.10
import PackageDescription
let package = Package(
    name: "Talus",
    platforms: [.macOS(.v14)],
    products: [.library(name: "TalusCore", targets: ["TalusCore"]), .executable(name: "Talus", targets: ["Talus"])],
    targets: [
        .target(name: "TalusCore", resources: [.copy("Resources/Talus.metal")]),
        .executableTarget(name: "Talus", dependencies: ["TalusCore"]),
        // Unit tests stay in memory. Integration tests use the disk and the GPU.
        .testTarget(name: "UnitTests", dependencies: ["TalusCore"], path: "Tests/Unit"),
        .testTarget(name: "IntegrationTests", dependencies: ["TalusCore"], path: "Tests/Integration"),
    ]
)
