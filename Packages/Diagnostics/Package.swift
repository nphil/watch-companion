// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Diagnostics",
    platforms: [.iOS("27.0"), .macOS("26.0")],
    products: [.library(name: "Diagnostics", targets: ["Diagnostics"])],
    targets: [
        .target(name: "Diagnostics"),
        .testTarget(name: "DiagnosticsTests", dependencies: ["Diagnostics"]),
    ]
)
