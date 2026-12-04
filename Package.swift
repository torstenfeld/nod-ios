// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "NodApp",
    platforms: [.iOS(.v16), .macOS(.v14)],
    products: [
        .library(name: "NodApp", targets: ["NodApp"]),
    ],
    dependencies: [
        .package(path: "NodKit"),
    ],
    targets: [
        .target(name: "NodApp", dependencies: [.product(name: "NodKit", package: "NodKit")]),
    ],
    swiftLanguageModes: [.v6]
)
