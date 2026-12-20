// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Macey",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "MaceyCore", targets: ["MaceyCore"]),
        .library(name: "MaceyKit", targets: ["MaceyKit"]),
    ],
    dependencies: [
        // main on 2026-11-03; the repository has no tags.
        .package(url: "https://github.com/kpgalligan/Slaude.git", revision: "4c6c2ca435350741796c3d461720a61e7149b378"),
    ],
    targets: [
        .target(name: "MaceyCore"),
        .target(
            name: "MaceyKit",
            dependencies: [
                "MaceyCore",
                .product(name: "Anthropic", package: "Slaude"),
            ]
        ),
        .testTarget(name: "MaceyCoreTests", dependencies: ["MaceyCore"]),
        .testTarget(
            name: "MaceyKitTests",
            dependencies: [
                "MaceyKit",
                "MaceyCore",
                .product(name: "Anthropic", package: "Slaude"),
            ]
        ),
    ]
)
