// swift-tools-version: 6.3
import PackageDescription

let package = Package(
    name: "CruxKit",
    platforms: [.iOS(.v26), .macOS(.v26)],
    products: [
        .library(name: "Domain", targets: ["Domain"]),
        .library(name: "Platform", targets: ["Platform"]),
        .library(name: "Features", targets: ["Features"]),
    ],
    targets: [
        .target(name: "Domain"),
        .target(name: "Platform", dependencies: ["Domain"], resources: [.copy("Seeds")]),
        .target(name: "Features", dependencies: ["Domain"], resources: [.process("Resources")]),
        .executableTarget(
            name: "crux-seed", dependencies: ["Domain", "Platform"], path: "Tools/Seed", exclude: ["goals.txt"]),
        .testTarget(name: "DomainTests", dependencies: ["Domain"]),
        .testTarget(name: "PlatformTests", dependencies: ["Platform"]),
        .testTarget(name: "FeaturesTests", dependencies: ["Features"]),
    ],
    swiftLanguageModes: [.v6]
)
