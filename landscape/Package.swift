// swift-tools-version: 6.4
import PackageDescription

let package = Package(
    name: "Landscape",
    platforms: [.macOS("27")],
    dependencies: [
        .package(url: "https://github.com/nucleus-os/nucleus-sdk", .upToNextMinor(from: "0.0.1"))
    ],
    targets: [
        .executableTarget(
            name: "Landscape",
            dependencies: [.product(name: "Nucleus", package: "nucleus-sdk")],
            resources: [.copy("Terrain.sksl")],
            swiftSettings: [.interoperabilityMode(.Cxx)],
            linkerSettings: [
                .unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path"], .when(platforms: [.macOS]))
            ])
    ],
    cxxLanguageStandard: .cxx20
)
