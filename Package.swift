// swift-tools-version:5.10
import PackageDescription
let package = Package(
    name: "Talus",
    platforms: [.macOS(.v14)],
    products: [.library(name: "TalusCore", targets: ["TalusCore"]), .executable(name: "Talus", targets: ["Talus"])],
    targets: [
        .target(name: "TalusCore", resources: [.copy("Resources/Talus.metal")]),
        .executableTarget(name: "Talus", dependencies: ["TalusCore"]),
        .testTarget(name: "TalusCoreTests", dependencies: ["TalusCore"]),
    ]
)
