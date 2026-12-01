// swift-tools-version: 6.0
//
// NutriFitKit holds everything in NutriFit that is not user interface.
//
// - NutriFitCore: plain Swift + Foundation. Domain values, validation rules, errors
//   and the active-profile session. Builds and is tested on any platform with a
//   Swift toolchain (Windows, macOS, Linux): `swift test` in this folder.
// - NutriFitData: SwiftData models, the two local stores (shared library and
//   private data) and the repositories that read and write them. Requires an Apple
//   platform; on other platforms the module compiles empty so `swift test` still
//   runs the Core tests.

import PackageDescription

let package = Package(
    name: "NutriFitKit",
    platforms: [
        .iOS(.v18),
        .macOS(.v15)
    ],
    products: [
        .library(name: "NutriFitCore", targets: ["NutriFitCore"]),
        .library(name: "NutriFitData", targets: ["NutriFitData"])
    ],
    targets: [
        .target(name: "NutriFitCore"),
        .target(name: "NutriFitData", dependencies: ["NutriFitCore"]),
        .testTarget(name: "NutriFitCoreTests", dependencies: ["NutriFitCore"]),
        .testTarget(name: "NutriFitDataTests", dependencies: ["NutriFitData", "NutriFitCore"])
    ]
)
