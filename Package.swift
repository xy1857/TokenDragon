// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "TokenDragon",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "TokenDragon"),
        .testTarget(name: "TokenDragonTests", dependencies: ["TokenDragon"])
    ]
)
