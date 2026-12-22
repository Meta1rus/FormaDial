// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "FormaDial",
    defaultLocalization: "ru",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "DialKit"),
        .executableTarget(name: "FormaDial", dependencies: ["DialKit"]),
        .testTarget(name: "DialKitTests", dependencies: ["DialKit"])
    ]
)
