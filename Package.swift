// swift-tools-version: 6.0
import PackageDescription

let package = Package(
  name: "LumaKey",
  platforms: [.macOS(.v15)],
  dependencies: [
    .package(url: "https://github.com/sindresorhus/KeyboardShortcuts", exact: "3.1.0")
  ],
  targets: [
    .target(name: "LumaCore"),
    .executableTarget(name: "LumaKey", dependencies: ["LumaCore", "KeyboardShortcuts"]),
    .testTarget(name: "LumaCoreTests", dependencies: ["LumaCore"]),
  ]
)
