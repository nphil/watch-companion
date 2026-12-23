// swift-tools-version: 6.2
import PackageDescription

// What the app decides, away from Apple's frameworks: where each watch's data lives and what goes to Home
// Assistant when.
let watchData = Target.Dependency.product(name: "WatchData", package: "WatchData")
let watchLink = Target.Dependency.product(name: "WatchLink", package: "WatchLink")
let watchStore = Target.Dependency.product(name: "WatchStore", package: "WatchStore")
let homeLink = Target.Dependency.product(name: "HomeLink", package: "HomeLink")

let package = Package(
    name: "AppCore",
    platforms: [.iOS("27.0"), .macOS("26.0")],
    products: [.library(name: "AppCore", targets: ["AppCore"])],
    dependencies: ["WatchData", "WatchLink", "WatchStore", "HomeLink"].map { .package(path: "../\($0)") },
    targets: [
        .target(name: "AppCore", dependencies: [watchData, watchLink, watchStore, homeLink]),
        .testTarget(name: "AppCoreTests", dependencies: [
            "AppCore", watchLink, watchStore, homeLink, .product(name: "PretendData", package: "WatchData"),
        ]),
    ]
)
