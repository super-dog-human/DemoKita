// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "DemoKitaKit",
    platforms: [.iOS(.v15), .macOS(.v14)],
    products: [.library(name: "DemoKitaKit", targets: ["DemoKitaKit"])],
    targets: [
        .target(name: "DemoKitaKit"),
        .testTarget(name: "DemoKitaKitTests", dependencies: ["DemoKitaKit"]),
    ]
)
