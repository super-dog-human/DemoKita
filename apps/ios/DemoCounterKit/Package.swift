// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "DemoCounterKit",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "DemoCounterKit", targets: ["DemoCounterKit"])],
    targets: [
        .target(name: "DemoCounterKit"),
        .testTarget(name: "DemoCounterKitTests", dependencies: ["DemoCounterKit"]),
    ]
)
