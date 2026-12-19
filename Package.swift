// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "TokenDragon",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "TokenDragon", linkerSettings: [
            .unsafeFlags(["-L.build/dragon-core", "-ldragon_core"]),
            .linkedFramework("Security"), .linkedFramework("SystemConfiguration"),
            .linkedLibrary("iconv")
        ]),
        .testTarget(name: "TokenDragonTests", dependencies: ["TokenDragon"])
    ]
)
