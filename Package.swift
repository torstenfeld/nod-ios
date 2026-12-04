// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "NodApp",
    platforms: [.iOS(.v16), .macOS(.v14)],
    products: [
        .library(name: "NodApp", targets: ["NodApp"]),
        .library(name: "NodShare", targets: ["NodShare"]),
    ],
    dependencies: [
        .package(path: "NodKit"),
    ],
    targets: [
        .target(name: "NodApp", dependencies: [.product(name: "NodKit", package: "NodKit")]),
        .target(
            name: "NodShare",
            dependencies: [.product(name: "NodKit", package: "NodKit")],
            // xtool links appex with -e _NSExtensionMain, so nothing references our code and it gets
            // dropped (xtool issues 313/379, zsign then fails). Force-load the principal class.
            linkerSettings: [.unsafeFlags(["-Xlinker", "-u", "-Xlinker", "_OBJC_CLASS_$_NodShareViewController"])]
        ),
    ],
    swiftLanguageModes: [.v6]
)
