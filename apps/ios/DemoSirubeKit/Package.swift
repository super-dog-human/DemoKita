// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "DemoSirubeKit",
    platforms: [.iOS(.v15), .macOS(.v14)],
    products: [.library(name: "DemoSirubeKit", targets: ["DemoSirubeKit"])],
    targets: [
        .target(name: "DemoSirubeKit"),
        .testTarget(name: "DemoSirubeKitTests", dependencies: ["DemoSirubeKit"]),
    ]
)
