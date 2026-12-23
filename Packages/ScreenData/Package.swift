// swift-tools-version: 6.2
import PackageDescription

// What the screens show, worked out from a store. It knows no brand of watch and no screen.
let watchData = Target.Dependency.product(name: "WatchData", package: "WatchData")
let watchStore = Target.Dependency.product(name: "WatchStore", package: "WatchStore")

let package = Package(
    name: "ScreenData",
    platforms: [.iOS("27.0"), .macOS("26.0")],
    products: [.library(name: "ScreenData", targets: ["ScreenData"])],
    dependencies: [.package(path: "../WatchData"), .package(path: "../WatchStore")],
    targets: [
        .target(name: "ScreenData", dependencies: [watchData, watchStore]),
        .testTarget(name: "ScreenDataTests", dependencies: ["ScreenData", watchData, watchStore]),
    ]
)
