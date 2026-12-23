// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "TallyCore",
    platforms: [.macOS("26.0"), .iOS("26.0")],
    products: [
        .library(name: "TallyCore", targets: ["TallyCore"]),
        .library(name: "TallySources", targets: ["TallySources"]),
        .library(name: "TallyLibrary", targets: ["TallyLibrary"])
    ],
    targets: [
        .target(name: "TallyCore"),
        .target(name: "TallySources", dependencies: ["TallyCore"]),
        .target(name: "TallyLibrary", dependencies: ["TallyCore"]),
        .testTarget(name: "TallyLibraryTests", dependencies: ["TallyLibrary", "TallyCore"]),
        .testTarget(name: "TallyCoreTests", dependencies: ["TallyCore"]),
        .testTarget(name: "TallySourcesTests", dependencies: ["TallySources", "TallyCore"])
    ]
)
