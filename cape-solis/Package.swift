// swift-tools-version: 6.4
import PackageDescription

let package = Package(
    name: "CapeSolis",
    platforms: [.macOS("27")],
    dependencies: [
        .package(url: "https://github.com/nucleus-os/nucleus-sdk", exact: "0.0.2")
    ],
    targets: [
        .executableTarget(
            name: "CapeSolis",
            dependencies: [.product(name: "Nucleus", package: "nucleus-sdk")],
            swiftSettings: [.interoperabilityMode(.Cxx)]),
        .testTarget(
            name: "CapeSolisTests", dependencies: ["CapeSolis"],
            swiftSettings: [.interoperabilityMode(.Cxx)])
    ],
    cxxLanguageStandard: .cxx20
)
