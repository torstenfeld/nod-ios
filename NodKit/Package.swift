// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "NodKit",
    platforms: [.iOS(.v16), .macOS(.v14)],
    products: [
        .library(name: "NodKit", targets: ["NodKit"]),
    ],
    targets: [
        .target(name: "NodKit"),
        .testTarget(
            name: "NodKitTests",
            dependencies: ["NodKit"],
            resources: [.copy("Fixtures")]
        ),
    ],
    swiftLanguageModes: [.v6]
)
