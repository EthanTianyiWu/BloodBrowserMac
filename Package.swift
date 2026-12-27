// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "BloodBrowserGUI",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "BloodBrowserGUI", targets: ["BloodBrowserGUI"])
    ],
    targets: [
        .executableTarget(
            name: "BloodBrowserGUI",
            path: "Sources/BloodBrowserGUI",
            resources: []
        )
    ]
)
