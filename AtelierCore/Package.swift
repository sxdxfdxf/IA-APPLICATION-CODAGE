// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "AtelierCore",
    platforms: [.iOS(.v17), .macOS(.v13)],
    products: [.library(name: "AtelierCore", targets: ["AtelierCore"])],
    targets: [
        .target(name: "AtelierCore"),
        .testTarget(name: "AtelierCoreTests", dependencies: ["AtelierCore"]),
    ]
)
