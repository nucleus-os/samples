import Nucleus

@main
struct LandscapeApp: App {
    var body: some Scene {
        WindowGroup("Landscape") {
            Landscape(effect: terrainShader)
        }
    }
}
