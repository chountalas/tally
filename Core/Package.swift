// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "TallyCore",
    platforms: [.macOS("26.0"), .iOS("26.0")],
    products: [
        .library(name: "TallyCore", targets: ["TallyCore"]),
        .library(name: "TallySources", targets: ["TallySources"])
    ],
    targets: [
        .target(name: "TallyCore"),
        .target(name: "TallySources", dependencies: ["TallyCore"]),
        .testTarget(name: "TallyCoreTests", dependencies: ["TallyCore"]),
        .testTarget(name: "TallySourcesTests", dependencies: ["TallySources", "TallyCore"])
    ]
)
