// swift-tools-version: 6.2
import PackageDescription

// What the app shows outside itself: widgets, answers by voice, and what is on its way to the watch. No screen and no
// Apple framework.
let screenData = Target.Dependency.product(name: "ScreenData", package: "ScreenData")

let package = Package(
    name: "Glance",
    platforms: [.iOS("27.0"), .macOS("26.0")],
    products: [.library(name: "Glance", targets: ["Glance"])],
    dependencies: [.package(path: "../ScreenData")],
    targets: [
        .target(name: "Glance", dependencies: [screenData]),
        .testTarget(name: "GlanceTests", dependencies: ["Glance", screenData]),
    ]
)
