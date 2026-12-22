// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "FlightCore",
    platforms: [.iOS(.v18), .macOS(.v14)],
    products: [.library(name: "FlightCore", targets: ["FlightCore"])],
    targets: [
        .target(name: "FlightCore"),
        .testTarget(name: "FlightCoreTests", dependencies: ["FlightCore"], exclude: ["Fixtures"]),
    ],
    swiftLanguageModes: [.v5]
)
