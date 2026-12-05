// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "CodexFriend",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(name: "CodexFriend", path: "Sources/CodexFriend")
    ]
)
