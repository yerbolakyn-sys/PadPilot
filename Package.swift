// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "PadPilot",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "PadPilot",
            path: "Sources/PadPilot"
        )
    ]
)
