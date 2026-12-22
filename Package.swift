// swift-tools-version:6.0
// Used only to build on Linux with xtool, see scripts/build_linux.sh. Xcode builds use project.yml.
import PackageDescription

let package = Package(
    name: "Flightfriend",
    platforms: [.iOS(.v18)],
    products: [.library(name: "Flightfriend", targets: ["Flightfriend"])],
    dependencies: [
        .package(path: "Packages/FlightCore"),
        .package(url: "https://github.com/maplibre/maplibre-gl-native-distribution", exact: "7.1.0"),
    ],
    targets: [
        .target(
            name: "Flightfriend",
            dependencies: ["FlightCore", .product(name: "MapLibre", package: "maplibre-gl-native-distribution")],
            path: "App",
            exclude: ["Resources", "Vision/Terrain.metal"]
        ),
    ],
    swiftLanguageModes: [.v5]
)
