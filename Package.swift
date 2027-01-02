// swift-tools-version: 6.0
import PackageDescription

let package = Package(
  name: "Slipglass",
  platforms: [.macOS(.v15)],
  products: [
    .library(name: "SlipglassCore", targets: ["SlipglassCore"]),
    .executable(name: "Slipglass", targets: ["Slipglass"]),
  ],
  dependencies: [
    .package(url: "https://github.com/sindresorhus/KeyboardShortcuts", exact: "3.1.0"),
    .package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.11.2"),
  ],
  targets: [
    .binaryTarget(
      name: "TinyASR",
      path: "Vendor/TinyASR.xcframework"
    ),
    .target(
      name: "SlipglassCore",
      dependencies: ["TinyASR"]
    ),
    .executableTarget(
      name: "Slipglass",
      dependencies: [
        "SlipglassCore",
        "KeyboardShortcuts",
        .product(name: "Sparkle", package: "Sparkle"),
      ]
    ),
    .testTarget(name: "SlipglassCoreTests", dependencies: ["SlipglassCore"]),
  ]
)
