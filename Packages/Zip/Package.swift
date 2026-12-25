// swift-tools-version: 6.2
import PackageDescription

// ZIP archives read and written where they lie on disk, so that gigabytes are never in memory. No brand, no Apple
// framework. zlib does the packing: Apple's SDK has it, on Linux `CZlib` names the system's.
let package = Package(
    name: "Zip",
    platforms: [.iOS("27.0"), .macOS("26.0")],
    products: [.library(name: "Zip", targets: ["Zip"]), .library(name: "PretendZip", targets: ["PretendZip"])],
    targets: [
        .systemLibrary(name: "CZlib", providers: [.apt(["zlib1g-dev"])]),
        .target(name: "Zip", dependencies: [.target(name: "CZlib", condition: .when(platforms: [.linux]))]),
        // Archives made up for tests, packed and odd ones too.
        .target(name: "PretendZip", dependencies: [.target(name: "CZlib", condition: .when(platforms: [.linux]))]),
        .testTarget(name: "ZipTests", dependencies: ["Zip", "PretendZip"]),
    ]
)
