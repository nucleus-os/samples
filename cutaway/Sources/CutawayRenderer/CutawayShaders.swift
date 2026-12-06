// The Cutaway shader library (MetalLibraryPlugin's output for shaders/cutaway, bundled as a
// resource of this target).

public import Foundation

public enum CutawayShaders {
    /// cutaway.metallib: the bake's and the materials' functions, compiled at build time.
    public static var url: URL {
        guard let url = Bundle.module.url(forResource: "cutaway", withExtension: "metallib") else {
            preconditionFailure("cutaway.metallib is missing from the CutawayRenderer bundle")
        }
        return url
    }
}
