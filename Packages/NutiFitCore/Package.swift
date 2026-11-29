// swift-tools-version: 5.9
//
// NutiFitCore contains everything in NutiFit that does not depend on UIKit, SwiftUI,
// SwiftData or CloudKit: the nutrition engine, unit conversions, the local food
// catalog, recipe import parsers, duplicate detection and sync conflict resolution.
//
// It is deliberately plain Foundation so it can be built and unit-tested on any
// platform with a Swift toolchain (macOS, Linux, Windows) — `swift test` in this folder.

import PackageDescription

let package = Package(
    name: "NutiFitCore",
    platforms: [
        .iOS(.v17),
        .macOS(.v14)
    ],
    products: [
        .library(name: "NutiFitCore", targets: ["NutiFitCore"])
    ],
    targets: [
        .target(
            name: "NutiFitCore",
            resources: [.process("Resources")]
        ),
        .testTarget(
            name: "NutiFitCoreTests",
            dependencies: ["NutiFitCore"]
        )
    ]
)
