// swift-tools-version: 6.4
// Cutaway: three lit rooms in a Nucleus window, rendered with NucleusGPU. It consumes
// Nucleus the way any app does, through the published SDK package.

import PackageDescription

/// Swift 6 language mode, strict memory safety, lifetime-dependent (`~Escapable`) types, explicit
/// import visibility, and warnings as errors: NucleusGPU's own settings.
let settings: [SwiftSetting] = [
    .swiftLanguageMode(.v6),
    .strictMemorySafety(),
    .enableExperimentalFeature("Lifetimes"),
    .enableUpcomingFeature("InternalImportsByDefault"),
    .enableUpcomingFeature("ExistentialAny"),
    .enableUpcomingFeature("MemberImportVisibility"),
    .treatAllWarnings(as: .error),
]

/// NucleusGPU builds with C++ interoperability, which every module importing it shares.
let gpuSettings = settings + [.interoperabilityMode(.Cxx)]

let package = Package(
    name: "Cutaway",
    platforms: [.macOS("27")],
    products: [
        .executable(name: "Cutaway", targets: ["Cutaway"])
    ],
    dependencies: [
        .package(url: "https://github.com/nucleus-os/nucleus-sdk", from: "0.8.0")
    ],
    targets: [
        // The rooms: geometry, lights, animation and the orbit camera, with no GPU or UI code,
        // and their textures and model.
        .target(
            name: "CutawayScene",
            resources: [.copy("resources")],
            swiftSettings: settings),
        // The structures the shaders share with the renderer.
        .target(name: "CutawayShaderTypes"),
        // The renderer, generic over the GPU device, with its shaders
        // (shaders/cutaway → cutaway.metallib).
        .target(
            name: "CutawayRenderer",
            dependencies: [
                "CutawayScene", "CutawayShaderTypes",
                .product(name: "NucleusGPU", package: "nucleus-sdk"),
            ],
            swiftSettings: gpuSettings,
            plugins: ["MetalLibraryPlugin"]),
        .executableTarget(
            name: "Cutaway",
            dependencies: [
                "CutawayRenderer", "CutawayScene",
                .product(name: "NucleusGPU", package: "nucleus-sdk"),
                .product(name: "Nucleus", package: "nucleus-sdk"),
                .product(name: "NucleusFoundation", package: "nucleus-sdk"),
            ],
            swiftSettings: gpuSettings,
            linkerSettings: [
                .unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path"], .when(platforms: [.macOS]))
            ]),
        // Compiles CutawayRenderer's shader directory into its resource bundle.
        .plugin(name: "MetalLibraryPlugin", capability: .buildTool()),

        .testTarget(
            name: "CutawaySceneTests", dependencies: ["CutawayScene"], swiftSettings: settings),
    ],
    cxxLanguageStandard: .cxx20
)
