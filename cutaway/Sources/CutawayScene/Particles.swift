// Particle lists for the translucent layers, steam puffs any room can emit, and the repeatable
// randomness that animates them (particles.c).

#if canImport(Darwin)
internal import Darwin
#else
internal import Glibc
#endif

/// A 32-bit hash.
public func mix32(_ x: UInt32) -> UInt32 {
    var x = x
    x ^= x >> 16
    x &*= 0x7feb_352d
    x ^= x >> 15
    x &*= 0x846c_a68b
    return x ^ (x >> 16)
}

/// A repeatable number in 0..<1 for an item and one of its properties.
public func random01(_ item: UInt32, _ property: UInt32) -> Double {
    Double(mix32(item &* 0x9e37_79b9 &+ mix32(property ^ 0x85eb_ca6b))) / 4_294_967_296.0
}

/// Particle `i` of a family cycling through a life of `life` seconds: its phase 0..<1 at `time`,
/// and a seed that changes each cycle. Particles of a family are staggered.
public func particleCycle(time: Double, index i: Int, life: Double, family: UInt32) -> (phase: Double, seed: UInt32) {
    let progress = time / life + Double(i) * 0.618034
    let seed = mix32(family &* 7919 &+ UInt32(truncatingIfNeeded: i) &* 131 &+ UInt32(progress.rounded(.down)))
    return (progress - progress.rounded(.down), seed)
}

/// The corners of a frame's particles, in the order they draw.
public struct ParticleList: ~Copyable {
    public private(set) var items = UniqueArray<Particle>()

    public init() {}

    public mutating func removeAll() { items.removeAll() }

    /// One corner of a particle; `axis` nil for a round sprite. Returns its index for changes.
    @discardableResult
    public mutating func addVertex(_ position: Vec3, axis: Vec3?, cornerX: Double, cornerY: Double, halfWidth: Double,
                                   halfLength: Double, data: Vec3, color: SIMD4<Double>) -> Int {
        let axis = axis ?? .zero
        items.append(Particle(
            position: SIMD3<Float>(position), axis: SIMD3<Float>(axis),
            corner: SIMD4<Float>(SIMD4(cornerX, cornerY, halfWidth, halfLength)),
            data: SIMD4<Float>(SIMD4(data, 0)), color: SIMD4<Float>(color)))
        return items.count - 1
    }

    /// A sprite centered at `position`: round when `axis` is nil, else stretched along it.
    public mutating func addSprite(_ position: Vec3, axis: Vec3?, halfWidth: Double, halfLength: Double, data: Vec3,
                                   color: SIMD4<Double>) {
        for (x, y) in Self.corners {
            addVertex(position, axis: axis, cornerX: x, cornerY: y, halfWidth: halfWidth, halfLength: halfLength,
                      data: data, color: color)
        }
    }

    /// A steam puff of radius `size` at `center`, `phase` 0..<1 through its life, `seed` from
    /// `particleCycle`, `noiseScale` for how fine its billows are. Keep puffs inside the walls.
    public mutating func addSteam(_ center: Vec3, size: Double, phase: Double, seed: UInt32, noiseScale: Double, alpha: Double) {
        let data = Vec3(random01(seed, 20), phase, noiseScale)
        let color = SIMD4<Double>(0.92, 0.95, 0.98, alpha)
        for (x, y) in Self.corners {
            let index = addVertex(center, axis: nil, cornerX: x, cornerY: y, halfWidth: size, halfLength: size,
                                  data: data, color: color)
            // Soft fade distance against scene geometry.
            items[index].data.w = Float(0.25 + 0.5 * size)
        }
    }

    private static let corners: [(Double, Double)] = [(-1, -1), (1, -1), (1, 1), (-1, 1)]
}
