// A wall bar: two mounting plates with standoffs, and a rod between them (bar_assembly.c).

/// The rod of a bar assembly, for what hangs on it.
public struct BarRod: Sendable, Equatable {
    /// How far the rod's axis stands off the wall.
    static let standOff = 0.25

    /// On the rod's axis, with local X along the rod.
    public var placement: Placement
    public var radius: Double

    /// The rod of the assembly mounted at `wall`.
    public init(wall: Placement) {
        placement = wall.moved(to: Vec3(0, 0, Self.standOff))
        radius = 0.052
    }
}

extension MeshBuilder {
    /// A bar assembly `length` long, centered on `placement` on the wall's face, local +Z out of
    /// the wall.
    public mutating func barAssembly(at placement: Placement, length: Double) {
        let rod = BarRod(wall: placement)
        color(metalColor)
        beginSurfaceMaterial(.steel)
        withSavedTransform { b in
            b.apply(placement)
            for side in [-1.0, 1.0] {
                let mountX = side * (length / 2 - 0.16)
                b.hardwareBox(mountX, 0, 0.027, width: 0.19, height: 0.21, depth: 0.055)
                b.cappedCylinder(from: Vec3(mountX, 0, 0), to: BarRod.standOff, radius: 0.045, vertical: false)
            }
        }
        withSavedTransform { b in
            b.apply(rod.placement)
            b.rotate(degrees: 90, 0, 1, 0)
            b.cappedCylinder(0, 0, 0, radius: rod.radius, length: length, vertical: false)
            b.endMaterial()
        }
    }
}
