// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "SkillSupplyChain",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [
        .library(name: "SkillSupplyChain", targets: ["SkillSupplyChain"])
    ],
    targets: [
        .target(name: "SkillSupplyChain"),
        .testTarget(name: "SkillSupplyChainTests", dependencies: ["SkillSupplyChain"])
    ]
)
