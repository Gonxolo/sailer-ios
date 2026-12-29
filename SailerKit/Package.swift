// swift-tools-version: 5.9
import PackageDescription

// Everything in Sailer that isn't a screen. Foundation only, so that it builds
// and its tests run on Linux too (see docs/DEVELOPMENT.md).
let package = Package(
    name: "SailerKit",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "SailerKit", targets: ["SailerKit"])],
    dependencies: [.package(url: "https://github.com/scinfu/SwiftSoup", exact: "2.15.1")],
    targets: [
        .target(name: "SailerKit", dependencies: ["SwiftSoup"]),
        .testTarget(name: "SailerKitTests", dependencies: ["SailerKit"]),
    ]
)
