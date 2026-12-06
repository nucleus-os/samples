// Pool outlines and the pool surface mesh (water_mesh.c): a fan and rings out to the outline,
// with a meniscus rising to meet the basin at the edge.

#if canImport(Darwin)
internal import Darwin
#else
internal import Glibc
#endif

extension WaterFootprint {
    /// The outline at `angle` degrees around from +X: the point, as a fraction of the radii, and
    /// its outward direction (divide by the radii for the true normal), both as (x, z). Basins
    /// use it too, so their walls follow the water.
    public static func outline(squareness: Double, angle: Int) -> (point: SIMD2<Double>, normal: SIMD2<Double>) {
        let c = cosDegrees(Double(angle)), s = sinDegrees(Double(angle))
        if squareness <= 2 { return (SIMD2(c, s), SIMD2(c, s)) }
        // Cos and Sin miss zero at the quarter turns by about 1e-8, which the small power
        // below would magnify into a visible step where the outline closes.
        let power = 2 / squareness
        let cx = abs(c) < 1e-6 ? 0 : c, sz = abs(s) < 1e-6 ? 0 : s
        return (SIMD2(copysign(pow(abs(cx), power), cx), copysign(pow(abs(sz), power), sz)),
                SIMD2(copysign(pow(abs(cx), 2 - power), cx), copysign(pow(abs(sz), 2 - power), sz)))
    }

    /// How far out world `x`, `z` is: 1 on the outline.
    public func radius(x: Double, z: Double) -> Double {
        let dx = x - centerX, dz = z - centerZ
        let c = cosDegrees(yawDegrees), s = sinDegrees(yawDegrees)
        let u = (c * dx - s * dz) / radiusX
        let v = (s * dx + c * dz) / radiusZ
        if squareness <= 2 { return hypot(u, v) }
        return pow(pow(abs(u), squareness) + pow(abs(v), squareness), 1 / squareness)
    }
}

/// A pool's surface: it spans `surface` and meets the basin at `contact`, `meniscusHeight`
/// higher.
public struct WaterPoolMesh: Sendable, Equatable {
    /// Where the meniscus starts, as a fraction of the way out.
    static let meniscusStart = 0.88

    /// Both outlines share the surface's yaw.
    public var surface, contact: WaterFootprint
    public var meniscusHeight: Double
    /// Carried in every vertex's texture coordinate t.
    public var opacity: Double
    /// The step the height function's slope is sampled over.
    public var normalStep: Double
    /// Rings out to the meniscus, and rings across it (0: no separate meniscus rings).
    public var rings, edgeRings: Int
    /// Degrees between the outline's samples.
    public var angleStep: Int

    public init(surface: WaterFootprint, contact: WaterFootprint, meniscusHeight: Double, opacity: Double,
                normalStep: Double, rings: Int, edgeRings: Int = 0, angleStep: Int) {
        self.surface = surface
        self.contact = contact
        self.meniscusHeight = meniscusHeight
        self.opacity = opacity
        self.normalStep = normalStep
        self.rings = rings
        self.edgeRings = edgeRings
        self.angleStep = angleStep
    }
}

extension MeshBuilder {
    /// A pool surface whose height at world `x`, `z` is `height(x, z)`.
    public mutating func waterPool(_ mesh: WaterPoolMesh, height: (_ x: Double, _ z: Double) -> Double) {
        let split = mesh.edgeRings != 0 ? WaterPoolMesh.meniscusStart : 1
        let innerStep = split / Double(mesh.rings)
        primitive(.triangleFan) { b in
            b.poolVertex(mesh, height, fraction: 0, angle: 0)
            for angle in stride(from: fullTurn, through: 0, by: -mesh.angleStep) {
                b.poolVertex(mesh, height, fraction: innerStep, angle: angle)
            }
        }

        for ring in 1..<(mesh.rings + mesh.edgeRings) {
            let edge = ring >= mesh.rings
            let step = edge ? (1 - split) / Double(mesh.edgeRings) : innerStep
            let inner = edge ? split + Double(ring - mesh.rings) * step : Double(ring) * step
            primitive(.quadStrip) { b in
                for angle in stride(from: 0, through: fullTurn, by: mesh.angleStep) {
                    b.poolVertex(mesh, height, fraction: inner + step, angle: angle)
                    b.poolVertex(mesh, height, fraction: inner, angle: angle)
                }
            }
        }
    }

    private mutating func poolVertex(_ mesh: WaterPoolMesh, _ height: (Double, Double) -> Double, fraction: Double,
                                     angle: Int) {
        let meniscusStart = WaterPoolMesh.meniscusStart
        let (point, outward) = WaterFootprint.outline(squareness: mesh.surface.squareness, angle: angle)
        let c = point.x, s = point.y, normalC = outward.x, normalS = outward.y
        let t = max(0, (fraction - meniscusStart) / (1 - meniscusStart))
        let curve = t * t * t
        let derivative = 3 * t * t / (1 - meniscusStart)

        let surface = mesh.surface, contact = mesh.contact
        let widthChange = contact.radiusX - surface.radiusX
        let lengthChange = contact.radiusZ - surface.radiusZ
        let centerXChange = contact.centerX - surface.centerX
        let centerZChange = contact.centerZ - surface.centerZ
        let radiusX = surface.radiusX + curve * widthChange
        let radiusZ = surface.radiusZ + curve * lengthChange
        let yawC = cosDegrees(surface.yawDegrees), yawS = sinDegrees(surface.yawDegrees)
        let localX = radiusX * c, localZ = radiusZ * s
        let x = surface.centerX + curve * centerXChange + fraction * (yawC * localX + yawS * localZ)
        let z = surface.centerZ + curve * centerZChange + fraction * (-yawS * localX + yawC * localZ)
        let y = height(x, z)
        let step = mesh.normalStep
        let slopeX = (height(x + step, z) - y) / step
        let slopeZ = (height(x, z + step) - y) / step

        // The outermost ring meets the basin at the raised waterline.
        let radialX = (radiusX + fraction * derivative * widthChange) * c
        let radialZ = (radiusZ + fraction * derivative * lengthChange) * s
        let dx = yawC * radialX + yawS * radialZ + derivative * centerXChange
        let dz = -yawS * radialX + yawC * radialZ + derivative * centerZChange
        let tangentX = -radiusX * normalS, tangentZ = radiusZ * normalC
        let crossX = yawC * tangentX + yawS * tangentZ
        let crossZ = -yawS * tangentX + yawC * tangentZ
        let area = crossZ * dx - crossX * dz
        let rise = mesh.meniscusHeight * derivative
        normal(-slopeX - crossZ * rise / area, 1, -slopeZ + crossX * rise / area)
        texCoord(fraction, mesh.opacity)
        vertex(x, y + mesh.meniscusHeight * curve, z)
    }
}
