// swift-tools-version: 6.1
import PackageDescription

// lld follows SwiftUI's autolink of SwiftUICore (iOS 18+ only) and binds symbols there that ld64 binds to
// SwiftUI, so the app dies in dyld on iOS 17. ld64 ignores that autolink; make lld do the same.
// The flag is lld-only; Xcode builds on macOS use Apple's ld, which needs no fix and rejects the option.
#if os(Linux)
let noSwiftUICore: [LinkerSetting] = [.unsafeFlags(["-Xlinker", "--ignore-auto-link-option=SwiftUICore"])]
#else
let noSwiftUICore: [LinkerSetting] = []
#endif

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
        .package(url: "https://github.com/getsentry/sentry-cocoa", exact: "9.36.1", traits: ["NoUIFramework"]),
    ],
    targets: [
        .target(
            name: "NodApp",
            dependencies: [
                .product(name: "NodKit", package: "NodKit"),
                .product(name: "SentrySPM", package: "sentry-cocoa"),
            ],
            linkerSettings: noSwiftUICore
        ),
        .target(
            name: "NodShare",
            dependencies: [.product(name: "NodKit", package: "NodKit")],
            // xtool links appex with -e _NSExtensionMain, so nothing references our code and it gets
            // dropped (xtool issues 313/379, zsign then fails). Force-load the principal class.
            linkerSettings: noSwiftUICore + [.unsafeFlags(["-Xlinker", "-u", "-Xlinker", "_OBJC_CLASS_$_NodShareViewController"])]
        ),
        .target(
            name: "NodWidget",
            // Entry stays xtool's _NSExtensionMain, which finds @main via __swift5_entry; keep _main from being
            // dead-stripped (xtool issue 313). Entering at _main instead is the layout 313 reports as SIGTRAP.
            linkerSettings: noSwiftUICore + [.unsafeFlags(["-Xlinker", "-u", "-Xlinker", "_main"])]
        ),
    ],
    swiftLanguageModes: [.v6]
)
