// swift-tools-version: 6.0
import PackageDescription

let package = Package(
  name: "LumaKey",
  platforms: [.macOS(.v15)],
  dependencies: [
    .package(url: "https://github.com/sindresorhus/KeyboardShortcuts", exact: "3.1.0"),
    .package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.11.2"),
  ],
  targets: [
    .target(name: "LumaCore"),
    .executableTarget(
      name: "LumaKey",
      dependencies: [
        "LumaCore",
        "KeyboardShortcuts",
        .product(name: "Sparkle", package: "Sparkle"),
      ]
    ),
    .testTarget(name: "LumaCoreTests", dependencies: ["LumaCore"]),
  ]
)
