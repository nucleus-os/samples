internal import Foundation

/// The rooms' assets: the textures and the shower figure, under `resources/` in this module's
/// bundle (see resources/SOURCES for their origins and licences).
public enum CutawayAssets {
    /// The directory that holds `resources/`, which the rooms' texture and model paths are
    /// relative to.
    public static var root: String {
        guard let path = Bundle.module.resourcePath else {
            fatalError("CutawayScene's resource bundle has no resource directory")
        }
        return path
    }
}
