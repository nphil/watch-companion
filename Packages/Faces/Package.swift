// swift-tools-version: 6.2
import PackageDescription

// The phone's half of the watch face: which designs there are, what the person chose, and the bytes the watch draws from.
let watchLink = Target.Dependency.product(name: "WatchLink", package: "WatchLink")
let appSources = Target.Dependency.product(name: "AppSources", package: "AppSources")

let package = Package(
    name: "Faces",
    platforms: [.iOS("27.0"), .macOS("26.0")],
    products: [.library(name: "Faces", targets: ["Faces"])],
    dependencies: [.package(path: "../WatchLink"), .package(path: "../AppSources")],
    targets: [
        .target(name: "Faces", dependencies: [watchLink, appSources]),
        .testTarget(name: "FacesTests", dependencies: ["Faces", watchLink, appSources], resources: [.copy("Files/bytes.json")]),
    ]
)
