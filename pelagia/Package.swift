// swift-tools-version: 6.4
import PackageDescription

let package = Package(
    name: "Pelagia",
    platforms: [.macOS("27")],
    dependencies: [
        .package(url: "https://github.com/nucleus-os/nucleus-sdk", from: "0.8.0")
    ],
    targets: [
        .executableTarget(
            name: "Pelagia",
            dependencies: [.product(name: "Nucleus", package: "nucleus-sdk")],
            swiftSettings: [.interoperabilityMode(.Cxx)],
            linkerSettings: [
                .unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path"], .when(platforms: [.macOS]))
            ])
    ],
    cxxLanguageStandard: .cxx20
)
