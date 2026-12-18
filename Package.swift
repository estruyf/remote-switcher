// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "RemoteSwitcher",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "RemoteSwitcher",
            path: "Sources/RemoteSwitcher",
            swiftSettings: [.swiftLanguageMode(.v5)]
        )
    ]
)
