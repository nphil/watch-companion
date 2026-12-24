// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "WatchLink",
    platforms: [.iOS("27.0"), .macOS("26.0")],
    products: [.library(name: "WatchLink", targets: ["WatchLink"])],
    dependencies: [.package(path: "../WatchData")],
    targets: [
        .target(name: "WatchLink", dependencies: [.product(name: "WatchData", package: "WatchData")]),
    ]
)
