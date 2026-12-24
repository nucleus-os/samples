// swift-tools-version: 6.4
import PackageDescription

let package = Package(
    name: "CapeSolis",
    platforms: [.macOS("27")],
    dependencies: [
        .package(url: "https://github.com/nucleus-os/nucleus-sdk", exact: "0.0.12")
    ],
    targets: [
        .executableTarget(
            name: "CapeSolis",
            dependencies: [.product(name: "Nucleus", package: "nucleus-sdk")]),
        .testTarget(name: "CapeSolisTests", dependencies: ["CapeSolis"])
    ]
)
