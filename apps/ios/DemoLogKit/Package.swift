// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "DemoLogKit",
    platforms: [.iOS(.v15), .macOS(.v14)],
    products: [.library(name: "DemoLogKit", targets: ["DemoLogKit"])],
    targets: [
        .target(name: "DemoLogKit"),
        .testTarget(name: "DemoLogKitTests", dependencies: ["DemoLogKit"]),
    ]
)
