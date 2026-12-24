// swift-tools-version: 6.2
import PackageDescription

// The phone's half of Outland, the map app on the watch. Apple forbids downloading code, so it is part of the app and
// shows once Outland is installed on the watch.
let watchLink = Target.Dependency.product(name: "WatchLink", package: "WatchLink")
let appSources = Target.Dependency.product(name: "AppSources", package: "AppSources")

let package = Package(
    name: "Outland",
    platforms: [.iOS("27.0"), .macOS("26.0")],
    products: [.library(name: "Outland", targets: ["Outland"])],
    dependencies: [.package(path: "../WatchLink"), .package(path: "../AppSources")],
    targets: [
        .target(name: "Outland", dependencies: [watchLink, appSources]),
        // Not part of the app: answers the watch simulator with the same code.
        .executableTarget(name: "PretendPhone", dependencies: ["Outland", appSources, watchLink]),
        .testTarget(name: "OutlandTests", dependencies: ["Outland", watchLink, appSources], resources: [.copy("Files/tiny.outmap"), .copy("Files/tiny.geojson")]),
    ]
)
