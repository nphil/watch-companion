// swift-tools-version: 6.2
import PackageDescription

// Everything that knows about Garmin watches.
let watchLink = Target.Dependency.product(name: "WatchLink", package: "WatchLink")
let watchData = Target.Dependency.product(name: "WatchData", package: "WatchData")

let package = Package(
    name: "Garmin",
    platforms: [.iOS("27.0"), .macOS("26.0")],
    products: ["GarminLink", "GarminFiles", "PretendGarmin"].map { .library(name: $0, targets: [$0]) },
    dependencies: [.package(path: "../WatchLink"), .package(path: "../WatchData"), .package(path: "../WatchStore")],
    targets: [
        .target(name: "GarminLink", dependencies: [watchLink]),
        .target(name: "GarminFiles", dependencies: ["GarminLink", watchData, watchLink]),
        .target(name: "PretendGarmin", dependencies: ["GarminLink", watchLink]),
        .testTarget(name: "GarminLinkTests", dependencies: ["GarminLink", "PretendGarmin", watchLink]),
        .testTarget(name: "GarminFilesTests", dependencies: [
            "GarminFiles", "GarminLink", watchData, watchLink, .product(name: "WatchStore", package: "WatchStore"),
        ]),
    ]
)
