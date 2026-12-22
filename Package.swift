// swift-tools-version:6.0
// Used only to build on Linux with xtool, see scripts/build_linux.sh. Xcode builds use project.yml.
import PackageDescription

// Without this the linker writes the deployment target into the app as its SDK version, and iOS then
// shows bars, sheets and controls in the look of that old version.
let sdk = Context.environment["IOS_SDK_VERSION"]
let linkerSettings: [LinkerSetting] = sdk.map {
    [.unsafeFlags(["-Xlinker", "-platform_version", "-Xlinker", "ios", "-Xlinker", "18.0", "-Xlinker", $0])]
} ?? []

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
            exclude: ["Resources", "Vision/Terrain.metal"],
            linkerSettings: linkerSettings
        ),
    ],
    swiftLanguageModes: [.v5]
)
