// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ArchivePilot",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "ArchivePilot",
            path: "Sources/ArchivePilot",
            swiftSettings: [.swiftLanguageMode(.v5)]
        )
    ]
)
