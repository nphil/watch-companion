// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "WatchStore",
    platforms: [.iOS("27.0"), .macOS("26.0")],
    products: [.library(name: "WatchStore", targets: ["WatchStore"])],
    dependencies: [
        .package(path: "../WatchData"),
        .package(url: "https://github.com/groue/GRDB.swift.git", from: "7.12.0"),
    ],
    targets: [
        .target(name: "WatchStore", dependencies: [
            .product(name: "WatchData", package: "WatchData"),
            .product(name: "GRDB", package: "GRDB.swift"),
        ]),
        .testTarget(name: "WatchStoreTests", dependencies: [
            "WatchStore",
            .product(name: "WatchData", package: "WatchData"),
            .product(name: "PretendData", package: "WatchData"),
            .product(name: "GRDB", package: "GRDB.swift"),
        ]),
    ]
)
