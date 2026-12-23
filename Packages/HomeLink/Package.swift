// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "HomeLink",
    platforms: [.iOS("27.0"), .macOS("26.0")],
    products: [.library(name: "HomeLink", targets: ["HomeLink"])],
    dependencies: [
        .package(path: "../WatchData"),
        .package(path: "../WatchLink"),
        .package(path: "../WatchStore"),
        .package(url: "https://github.com/apple/swift-crypto.git", from: "4.0.0"),
    ],
    targets: [
        .target(name: "HomeLink", dependencies: [
            .product(name: "WatchStore", package: "WatchStore"),
            .product(name: "WatchData", package: "WatchData"),
            // Apple's own CryptoKit serves there.
            .product(name: "Crypto", package: "swift-crypto", condition: .when(platforms: [.linux])),
        ]),
        .testTarget(
            name: "HomeLinkTests",
            dependencies: ["HomeLink", .product(name: "WatchData", package: "WatchData"),
                           .product(name: "WatchLink", package: "WatchLink")],
            resources: [.copy("contract")]),
    ]
)
