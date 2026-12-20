// swift-tools-version: 6.4
import PackageDescription

let package = Package(
    name: "OrbitStudio",
    platforms: [.macOS("27")],
    dependencies: [
        .package(url: "https://github.com/nucleus-os/nucleus-sdk", .upToNextMinor(from: "0.0.1"))
    ],
    targets: [
        .executableTarget(
            name: "OrbitStudio",
            dependencies: [.product(name: "Nucleus", package: "nucleus-sdk")],
            swiftSettings: [.interoperabilityMode(.Cxx)])
    ],
    cxxLanguageStandard: .cxx20
)
