// Where fixtures stand (placement.h, mount_frame.h).

/// Every room shares one scale: a unit is about 0.3 m, and a floor tile is this many units
/// square. Rooms are whole tiles wide and deep, so floor grids line up with their walls.
public let floorTileSize = 3.5

/// A position and a turn about +Y (positive as `glRotated`).
public struct Placement: Sendable, Equatable {
    public var position: Vec3
    public var yawDegrees: Double

    public init(_ position: Vec3 = .zero, yawDegrees: Double = 0) {
        self.position = position
        self.yawDegrees = yawDegrees
    }

    public func direction(_ local: Vec3) -> Vec3 {
        let c = cosDegrees(yawDegrees), s = sinDegrees(yawDegrees)
        return Vec3(c * local.x + s * local.z, local.y, -s * local.x + c * local.z)
    }

    public func point(_ local: Vec3) -> Vec3 { position + direction(local) }

    /// The same placement moved to a local point.
    public func moved(to local: Vec3) -> Placement {
        Placement(point(local), yawDegrees: yawDegrees)
    }

    /// What `placementApply` multiplies onto the matrix stack.
    public var transform: Transform {
        .translation(position.x, position.y, position.z) * .rotation(degrees: yawDegrees, axis: Vec3(0, 1, 0))
    }
}

/// A right-handed frame with X along the fixture and Z out of its mounting face.
public struct MountFrame: Sendable, Equatable {
    public var origin, along, across, outward: Vec3

    /// Inputs in the parent's local coordinates. `along` and `outward` must be nonzero and
    /// nonparallel; `outward` defines the face, and `along` is projected onto it.
    public init(parent: Placement, origin: Vec3, along: Vec3, outward: Vec3) {
        let outward = normalize(parent.direction(outward))
        let across = normalize(cross(outward, parent.direction(along)))
        self.origin = parent.point(origin)
        self.along = cross(across, outward)
        self.across = across
        self.outward = outward
    }

    public func direction(_ local: Vec3) -> Vec3 {
        along * local.x + across * local.y + outward * local.z
    }

    public func point(_ local: Vec3) -> Vec3 { origin + direction(local) }

    /// What `mountApply` multiplies onto the matrix stack.
    public var transform: Transform {
        Transform(SIMD4(along, 0), SIMD4(across, 0), SIMD4(outward, 0), SIMD4(origin, 1))
    }
}
