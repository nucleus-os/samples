// swift-tools-version: 6.4
import PackageDescription

let package = Package(
    name: "Pelagia",
    platforms: [.macOS("27")],
    dependencies: [
        .package(url: "https://github.com/nucleus-os/nucleus-sdk", exact: "0.0.13")
    ],
    targets: [
        .executableTarget(
            name: "Pelagia",
            dependencies: [.product(name: "Nucleus", package: "nucleus-sdk")])
    ]
)
