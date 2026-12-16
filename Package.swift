// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Planner",
    platforms: [.macOS(.v15)],
    targets: [
        .executableTarget(name: "Planner", path: "Sources/Planner")
    ],
    swiftLanguageModes: [.v5]
)
