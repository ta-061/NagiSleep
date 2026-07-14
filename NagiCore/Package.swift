// swift-tools-version: 6.2

import PackageDescription

let package = Package(
  name: "NagiCore",
  defaultLocalization: "ja",
  platforms: [
    .iOS(.v18),
    .watchOS(.v11),
    .macOS(.v15),
  ],
  products: [
    .library(name: "NagiCore", targets: ["NagiCore"])
  ],
  targets: [
    .target(name: "NagiCore"),
    .testTarget(name: "NagiCoreTests", dependencies: ["NagiCore"]),
  ]
)
