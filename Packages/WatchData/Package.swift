// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "WatchData",
    platforms: [.iOS("27.0"), .macOS("26.0")],
    products: [.library(name: "WatchData", targets: ["WatchData"])],
    dependencies: [.package(path: "../WatchLink")],
    targets: [
        .target(name: "WatchData", dependencies: [.product(name: "WatchLink", package: "WatchLink")]),
        .testTarget(name: "WatchDataTests", dependencies: ["WatchData", .product(name: "WatchLink", package: "WatchLink")]),
    ]
)
