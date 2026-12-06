// A wood cabinet with two doors hinged at its outer edges and an optional recessed plinth
// (cabinet.c). The doors are scene objects of their own (`door(_:open:)`).

public struct Cabinet: Sendable, Equatable {
    /// The panels of the box.
    static let panel = 0.105
    static let doorThickness = 0.12
    /// The toe kick, back from the front of the box.
    static let plinthRecess = 0.25
    /// The box's edge showing beside each door.
    static let sideReveal = 0.085
    /// Between the doors.
    static let middleGap = 0.07
    static let plinthTint = SIMD4<Float>(0.76, 0.73, 0.69, 1)

    /// The center of its back edge at the bottom, facing +Z at yaw 0.
    public var placement: Placement
    /// Overall, including the plinth and doors.
    public var width, height, depth: Double
    /// Zero for a wall cabinet.
    public var plinthHeight: Double
    /// A shelf inside, about a third of the way up.
    public var shelf: Bool
    /// No top panel, for a sink that drops into it.
    public var openTop: Bool
    public var texture: TextureName
    /// World units per texture tile.
    public var textureRepeat: Double

    public init(placement: Placement = Placement(), width: Double = 0, height: Double, depth: Double,
                plinthHeight: Double = 0, shelf: Bool = false, openTop: Bool = false, texture: TextureName,
                textureRepeat: Double) {
        self.placement = placement
        self.width = width
        self.height = height
        self.depth = depth
        self.plinthHeight = plinthHeight
        self.shelf = shelf
        self.openTop = openTop
        self.texture = texture
        self.textureRepeat = textureRepeat
    }

    /// The plinth and the box: a scene object's drawing.
    public func draw(into b: inout MeshBuilder) {
        let panel = Self.panel
        let boxDepth = depth - Self.doorThickness
        let bottom = plinthHeight, boxHeight = height - bottom
        let edge = width / 2, inner = edge - panel
        let plinthDepth = boxDepth - Self.plinthRecess
        func woodBox(_ b: inout MeshBuilder, _ min: Vec3, _ max: Vec3) {
            b.texturedBox(texture, repeatSize: textureRepeat, from: min, to: max)
        }

        b.withSavedTransform { b in
            b.apply(placement)
            b.beginSurfaceMaterial(.wood)
            if bottom > 0 {
                b.color(Self.plinthTint)
                woodBox(&b, Vec3(-inner, 0, 0), Vec3(inner, bottom, plinthDepth))
            }

            b.color(1, 1, 1)
            woodBox(&b, Vec3(-edge, bottom, 0), Vec3(-inner, height, boxDepth))
            woodBox(&b, Vec3(inner, bottom, 0), Vec3(edge, height, boxDepth))
            woodBox(&b, Vec3(-inner, bottom, 0), Vec3(inner, bottom + panel, boxDepth))
            if !openTop {
                woodBox(&b, Vec3(-inner, height - panel, 0), Vec3(inner, height, boxDepth))
            }
            woodBox(&b, Vec3(-inner, bottom + panel, 0), Vec3(inner, height - panel, panel))
            if shelf {
                let y = bottom + 0.38 * boxHeight
                woodBox(&b, Vec3(-inner, y - 0.0425, panel), Vec3(inner, y + 0.0425, boxDepth - 0.30))
            }
            b.endMaterial()
        }
    }

    /// The door on `side`, open that far. The doors cover the box's front between its side
    /// edges, one panel in from the top and bottom.
    public func door(_ side: HingeSide, open: Double) -> CabinetDoor {
        let boxHeight = height - plinthHeight
        let doorHeight = boxHeight - 2 * Self.panel
        let hinge = Vec3(side.sign * (width / 2 - Self.sideReveal), plinthHeight + Self.panel, depth)
        return CabinetDoor(
            hinge: Placement(placement.point(hinge), yawDegrees: placement.yawDegrees),
            hingeSide: side,
            width: (width - 2 * Self.sideReveal - Self.middleGap) / 2,
            height: doorHeight,
            thickness: Self.doorThickness,
            swingDegrees: 100,
            open: open,
            material: .wood, texture: texture, textureRepeat: textureRepeat,
            pullInset: 0.225, pullHeight: doorHeight - 0.28)
    }
}
