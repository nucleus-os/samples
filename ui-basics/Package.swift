// swift-tools-version: 6.4
// UI basics: a NucleusUI window with text, controls, scrolling, animation and gestures,
// consuming Nucleus through the published SDK package.

import PackageDescription

let package = Package(
    name: "UIBasics",
    platforms: [.macOS("27")],
    products: [
        .executable(name: "UIBasics", targets: ["UIBasics"])
    ],
    dependencies: [
        .package(url: "https://github.com/nucleus-os/nucleus-sdk", .upToNextMinor(from: "0.40.0"))
    ],
    targets: [
        .executableTarget(
            name: "UIBasics",
            dependencies: [.product(name: "Nucleus", package: "nucleus-sdk")],
            // Nucleus builds with C++ interoperability, which every module importing it shares.
            swiftSettings: [.swiftLanguageMode(.v6), .interoperabilityMode(.Cxx)],
            linkerSettings: [
                .unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path"], .when(platforms: [.macOS]))
            ])
    ],
    cxxLanguageStandard: .cxx20
)
