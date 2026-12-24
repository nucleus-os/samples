// swift-tools-version: 6.4
import PackageDescription

let package = Package(
    name: "Landscape",
    platforms: [.macOS("27")],
    dependencies: [
        .package(url: "https://github.com/nucleus-os/nucleus-sdk", exact: "0.0.12")
    ],
    targets: [
        .executableTarget(
            name: "Landscape",
            dependencies: [.product(name: "Nucleus", package: "nucleus-sdk")]),
        .testTarget(
            name: "LandscapeTests",
            dependencies: ["Landscape", .product(name: "Nucleus", package: "nucleus-sdk")])
    ]
)
