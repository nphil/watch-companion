// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "WatchData",
    platforms: [.iOS("27.0"), .macOS("26.0")],
    products: [
        .library(name: "WatchData", targets: ["WatchData"]),
        .library(name: "PretendData", targets: ["PretendData"]),
    ],
    targets: [
        .target(name: "WatchData"),
        .target(name: "PretendData", dependencies: ["WatchData"]),
    ]
)
