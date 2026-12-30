// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "BigBrother",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "BigBrotherCore"),
        .executableTarget(name: "BigBrother", dependencies: ["BigBrotherCore"]),
        .executableTarget(name: "bigbrother-helper", dependencies: ["BigBrotherCore"]),
        // Counts camera frames, to check that blocking works.
        .executableTarget(name: "camera-probe"),
        // Plain executable instead of XCTest, which the Command Line Tools lack.
        .executableTarget(name: "core-checks", dependencies: ["BigBrotherCore"]),
    ]
)
