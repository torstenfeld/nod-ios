// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "NodApp",
    platforms: [.iOS(.v16), .macOS(.v14)],
    products: [
        .library(name: "NodApp", targets: ["NodApp"]),
        .library(name: "NodShare", targets: ["NodShare"]),
        .library(name: "NodWidget", targets: ["NodWidget"]),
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
        .target(
            name: "NodWidget",
            // Entry stays xtool's _NSExtensionMain, which finds @main via __swift5_entry; keep _main from being
            // dead-stripped (xtool issue 313). Entering at _main instead is the layout 313 reports as SIGTRAP.
            linkerSettings: [.unsafeFlags(["-Xlinker", "-u", "-Xlinker", "_main"])]
        ),
    ],
    swiftLanguageModes: [.v6]
)
