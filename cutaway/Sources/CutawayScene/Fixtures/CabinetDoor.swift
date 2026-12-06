// A slab cabinet door with a bar pull (cabinet_door.c). It hangs on one vertical edge and swings
// outward: it draws closed around its hinge, and its placement adds the hinge position and the
// swing, so the static drawing stays valid as the door moves. Doors that open together, like a
// pair, are given the same `open`.

/// Which vertical edge a door hangs on, seen from the front.
public enum HingeSide: Int, Sendable, CaseIterable {
    case left = -1
    case right = 1

    /// −1 or 1, as the reference multiplies by it.
    public var sign: Double { Double(rawValue) }
}

public struct CabinetDoor: Sendable, Equatable {
    /// The bottom of the hinge line, on the front face; yaw sets which way the closed door
    /// faces (0: toward +Z).
    public var hinge: Placement
    public var hingeSide: HingeSide
    public var width, height, thickness: Double
    /// How far it turns when fully open.
    public var swingDegrees: Double
    /// 0 closed to 1 fully open.
    public var open: Double
    public var material: SurfaceMaterial
    public var texture: TextureName
    /// World units per texture tile.
    public var textureRepeat: Double
    /// From the free edge to the pull.
    public var pullInset: Double
    /// From the bottom to the middle of the pull.
    public var pullHeight: Double

    public init(hinge: Placement, hingeSide: HingeSide, width: Double, height: Double, thickness: Double,
                swingDegrees: Double, open: Double, material: SurfaceMaterial, texture: TextureName,
                textureRepeat: Double, pullInset: Double, pullHeight: Double) {
        self.hinge = hinge
        self.hingeSide = hingeSide
        self.width = width
        self.height = height
        self.thickness = thickness
        self.swingDegrees = swingDegrees
        self.open = open
        self.material = material
        self.texture = texture
        self.textureRepeat = textureRepeat
        self.pullInset = pullInset
        self.pullHeight = pullHeight
    }

    /// The closed door around its hinge: the hinge line is the Y axis from the door's bottom,
    /// the front face is at z = 0, and the door reaches along X away from its hinge side. The
    /// pull is a vertical bar held off the front by two standoffs.
    public func draw(into b: inout MeshBuilder) {
        let away = -hingeSide.sign
        b.color(1, 1, 1)
        b.beginSurfaceMaterial(material)
        let edge = away * width
        b.texturedBox(texture, repeatSize: textureRepeat,
                      from: Vec3(min(0, edge), 0, -thickness), to: Vec3(max(0, edge), height, 0))

        let pullX = away * (width - pullInset)
        b.color(metalColor)
        b.beginSurfaceMaterial(.steel)
        b.cappedCylinder(pullX, pullHeight, 0.09, radius: 0.036, length: 0.38, vertical: true)
        b.cappedCylinder(pullX, pullHeight + 0.13, 0.05, radius: 0.028, length: 0.09, vertical: false)
        b.cappedCylinder(pullX, pullHeight - 0.13, 0.05, radius: 0.028, length: 0.09, vertical: false)
        b.endMaterial()
    }

    /// The hinge turned by the swing: opening turns the door outward, away from the front.
    public var placement: Placement {
        var swung = hinge
        swung.yawDegrees += hingeSide.sign * swingDegrees * open
        return swung
    }

    /// What `cabinetDoorPlace` applies.
    public var transform: Transform { placement.transform }
}
