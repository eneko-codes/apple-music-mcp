// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "apple-music-mcp",
    platforms: [.macOS("27.0")],
    targets: [
        .target(name: "MusicMCPCore"),
        .executableTarget(
            name: "apple-music-mcp",
            dependencies: ["MusicMCPCore"],
            linkerSettings: [
                .unsafeFlags([
                    "-Xlinker", "-sectcreate",
                    "-Xlinker", "__TEXT",
                    "-Xlinker", "__info_plist",
                    "-Xlinker", "Resources/Info.plist",
                ])
            ]
        ),
        .testTarget(name: "MusicMCPCoreTests", dependencies: ["MusicMCPCore"]),
    ]
)
