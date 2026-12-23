// swift-tools-version: 6.2
import PackageDescription

let watchLink = Target.Dependency.product(name: "WatchLink", package: "WatchLink")

let package = Package(
    name: "AppSources",
    platforms: [.iOS("27.0"), .macOS("26.0")],
    products: [.library(name: "AppSources", targets: ["AppSources"])],
    dependencies: [
        .package(path: "../WatchLink"),
        .package(url: "https://github.com/apple/swift-crypto.git", from: "4.0.0"),
    ],
    targets: [
        .target(name: "AppSources", dependencies: [
            watchLink,
            // Apple's own CryptoKit serves there.
            .product(name: "Crypto", package: "swift-crypto", condition: .when(platforms: [.linux])),
        ]),
        .testTarget(name: "AppSourcesTests", dependencies: ["AppSources", watchLink]),
    ]
)
