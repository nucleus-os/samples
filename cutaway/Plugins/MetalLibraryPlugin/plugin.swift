// Offline MSL compilation: every .metal file of a target's shader directory → .air → one
// metallib, which becomes a resource of the target the plugin is applied to.
//
// Every set compiles as MSL 4.1, the newest version the macOS 27 SDK's compiler accepts (the
// package requires macOS 27).
//
// Each target that applies the plugin has its own shader set: its directory, the header
// directories its sources include, the library's name and its math mode.
// - CutawayRenderer: shaders/cutaway → cutaway.metallib, with fast math.
// The engine's own shaders compile as SwiftPM resources of the Nucleus SDK's EngineShaders.
//
// SwiftPM gives build-tool plugins no build configuration, so there is one compilation: -O3
// plus line tables and recorded sources, so Xcode GPU frame captures show source in every build.

import Foundation
import PackagePlugin

struct ShaderSet {
    /// Relative to the package root.
    var directory: String
    var includes: [String]
    var library: String
    var mathFlags: [String]
}

let shaderSets: [String: ShaderSet] = [
    "CutawayRenderer": ShaderSet(
        directory: "shaders/cutaway", includes: ["Sources/CutawayShaderTypes/include"], library: "cutaway",
        mathFlags: ["-ffast-math"]),
]

struct UnknownShaderTarget: Error, CustomStringConvertible {
    var target: String
    var description: String { "MetalLibraryPlugin has no shader set for target \(target)" }
}

@main
struct MetalLibraryPlugin: BuildToolPlugin {
    func createBuildCommands(context: PluginContext, target: any Target) throws -> [Command] {
        guard let set = shaderSets[target.name] else { throw UnknownShaderTarget(target: target.name) }
        let root = context.package.directoryURL
        let shaderDir = root.appending(path: set.directory)
        let includeDirs = set.includes.map { root.appending(path: $0) }
        let files = try FileManager.default.contentsOfDirectory(
            at: shaderDir, includingPropertiesForKeys: nil
        ).sorted { $0.lastPathComponent < $1.lastPathComponent }
        let sources = files.filter { $0.pathExtension == "metal" }
        // Any header can reach any source through the include chain, so every header is an
        // input of every compilation.
        var headers = files.filter { $0.pathExtension == "h" }
        for dir in includeDirs {
            headers += try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)
                .filter { $0.pathExtension == "h" }
        }

        let xcrun = URL(filePath: "/usr/bin/xcrun")
        let work = context.pluginWorkDirectoryURL
        var commands: [Command] = []
        var airs: [URL] = []
        for source in sources {
            let air = work.appending(path: source.deletingPathExtension().lastPathComponent + ".air")
            airs.append(air)
            commands.append(.buildCommand(
                displayName: "Compiling \(source.lastPathComponent)",
                executable: xcrun,
                arguments: ["-sdk", "macosx", "metal", "-std=metal4.1", "-c"] + set.mathFlags + [
                    "-Wno-unused-variable", "-O3", "-gline-tables-only", "-frecord-sources",
                    "-I", shaderDir.path,
                ] + includeDirs.flatMap { ["-I", $0.path] } + [source.path, "-o", air.path],
                inputFiles: [source] + headers,
                outputFiles: [air]))
        }
        let library = work.appending(path: set.library + ".metallib")
        commands.append(.buildCommand(
            displayName: "Linking \(set.library).metallib",
            executable: xcrun,
            arguments: ["-sdk", "macosx", "metallib"] + airs.map(\.path) + ["-o", library.path],
            inputFiles: airs,
            outputFiles: [library]))
        return commands
    }
}
