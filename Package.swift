// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "VDeskLayout",
    platforms: [.macOS("27.0")],
    products: [
        .library(name: "VDeskCore", targets: ["VDeskCore"]),
        .executable(name: "vdesk", targets: ["vdesk"]),
    ],
    targets: [
        .target(name: "VDeskCore"),
        .executableTarget(name: "vdesk", dependencies: ["VDeskCore"]),
        .executableTarget(name: "testwindow"),
        .testTarget(name: "VDeskCoreTests", dependencies: ["VDeskCore"]),
    ]
)
