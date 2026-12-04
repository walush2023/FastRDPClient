// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "FastRDPClient",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "FastRDPClient",
            path: "Sources/FastRDPClient"
        ),
    ]
)
