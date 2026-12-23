// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "WatchLink",
    platforms: [.iOS("27.0"), .macOS("26.0")],
    products: [
        .library(name: "WatchLink", targets: ["WatchLink"]),
        .library(name: "PretendWatch", targets: ["PretendWatch"]),
    ],
    targets: [
        .target(name: "WatchLink"),
        .target(name: "PretendWatch", dependencies: ["WatchLink"]),
        .testTarget(name: "WatchLinkTests", dependencies: ["WatchLink", "PretendWatch"]),
    ]
)
