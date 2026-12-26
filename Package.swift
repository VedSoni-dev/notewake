// swift-tools-version: 6.2
import PackageDescription

let v5: [SwiftSetting] = [.swiftLanguageMode(.v5)]
let package = Package(
    name: "Notewake",
    platforms: [.macOS("26.0")],
    targets: [
        .target(name: "NotewakeKit", swiftSettings: v5),
        .executableTarget(name: "Notewake", dependencies: ["NotewakeKit"], swiftSettings: v5),
        .executableTarget(name: "notewake-mcp", dependencies: ["NotewakeKit"], swiftSettings: v5),
        .testTarget(name: "NotewakeKitTests", dependencies: ["NotewakeKit"], swiftSettings: v5),
    ]
)
