// swift-tools-version: 6.2
import PackageDescription

// Everything that knows about Garmin watches.
let watchLink = Target.Dependency.product(name: "WatchLink", package: "WatchLink")
let watchData = Target.Dependency.product(name: "WatchData", package: "WatchData")

let package = Package(
    name: "Garmin",
    platforms: [.iOS("27.0"), .macOS("26.0")],
    products: ["GarminLink", "GarminFiles", "GarminHistory", "PretendGarmin"].map { .library(name: $0, targets: [$0]) },
    dependencies: ["WatchLink", "WatchData", "WatchStore", "Zip", "AppCore"].map { .package(path: "../\($0)") },
    targets: [
        .target(name: "GarminLink", dependencies: [watchLink]),
        .target(name: "GarminFiles", dependencies: ["GarminLink", watchData, watchLink]),
        .target(name: "GarminHistory", dependencies: ["GarminFiles", watchData, .product(name: "Zip", package: "Zip")]),
        .target(name: "PretendGarmin", dependencies: ["GarminLink", watchLink]),
        .testTarget(name: "GarminLinkTests", dependencies: ["GarminLink", "PretendGarmin", watchLink]),
        .testTarget(name: "GarminHistoryTests", dependencies: [
            "GarminHistory", "GarminFiles", watchData, .product(name: "WatchStore", package: "WatchStore"),
            .product(name: "AppCore", package: "AppCore"),
            .product(name: "PretendZip", package: "Zip"), .product(name: "Zip", package: "Zip"),
        ]),
        .testTarget(name: "GarminFilesTests", dependencies: [
            "GarminFiles", "GarminLink", watchData, watchLink, .product(name: "WatchStore", package: "WatchStore"),
        ]),
    ]
)
