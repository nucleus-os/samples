import Nucleus
#if !arch(wasm32)
import Foundation
#endif

@main
struct LandscapeApp: App {
    var body: some Scene {
        WindowGroup("Landscape") {
            Landscape(effect: Self.terrain)
        }
    }

    private static let terrain: String = {
        #if arch(wasm32)
        let source = WebResources.text(named: "Terrain.sksl")
        #else
        let source = Bundle.module.url(forResource: "Terrain", withExtension: "sksl")
            .flatMap { try? String(contentsOf: $0, encoding: .utf8) }
        #endif
        guard let source else { fatalError("Missing Terrain.sksl") }
        return source
    }()
}
