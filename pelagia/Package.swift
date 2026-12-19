// swift-tools-version: 6.4
import PackageDescription

let package = Package(
    name: "Pelagia",
    platforms: [.macOS("27")],
    dependencies: [
        .package(url: "https://github.com/nucleus-os/nucleus-sdk", .upToNextMinor(from: "0.0.1"))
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
