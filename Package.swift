// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "LumaKey",
    platforms: [.macOS(.v15)],
    targets: [
        .target(name: "LumaCore"),
        .executableTarget(name: "LumaKey", dependencies: ["LumaCore"]),
        .testTarget(name: "LumaCoreTests", dependencies: ["LumaCore"])
    ]
)
