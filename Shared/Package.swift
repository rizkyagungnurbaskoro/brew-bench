// swift-tools-version:5.9
import PackageDescription

// Model dan DTO yang dipakai bersama oleh server (Vapor) dan app iOS.
let package = Package(
    name: "BrewShared",
    platforms: [.iOS(.v17), .macOS(.v13)],
    products: [
        .library(name: "BrewShared", targets: ["BrewShared"])
    ],
    targets: [
        .target(name: "BrewShared"),
        .testTarget(name: "BrewSharedTests", dependencies: ["BrewShared"])
    ]
)
