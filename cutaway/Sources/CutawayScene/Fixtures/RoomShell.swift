// A cutaway room's shell (room_shell.c): the floor slab and the back and right walls, cut
// around their openings, with the front, left side and ceiling left open.

/// A rectangular hole in a wall. Coordinates along a wall are world X on the back wall and world
/// Z on the right wall.
public struct WallOpening: Sendable, Equatable {
    public var along, y, width, height: Double

    public init(along: Double, y: Double, width: Double, height: Double) {
        self.along = along
        self.y = y
        self.width = width
        self.height = height
    }
}

/// How a floor or wall's inside face is finished.
public struct RoomFinish: Sendable, Equatable {
    public var material: SurfaceMaterial
    public var tint: SIMD3<Float>
    /// Nil uses the material without a texture.
    public var texture: TextureName?
    /// World units per image.
    public var repeatU, repeatV: Double
    /// Use the tile shader instead of the surface material.
    public var tiled: Bool
    /// Subdivisions per axis for a tiled floor.
    public var floorTilesPerImage: Int

    public init(material: SurfaceMaterial, tint: SIMD3<Float>, texture: TextureName? = nil, repeatU: Double = 1,
                repeatV: Double = 1, tiled: Bool = false, floorTilesPerImage: Int = 1) {
        precondition(repeatU > 0 && repeatV > 0 && floorTilesPerImage > 0)
        self.material = material
        self.tint = tint
        self.texture = texture
        self.repeatU = repeatU
        self.repeatV = repeatV
        self.tiled = tiled
        self.floorTilesPerImage = floorTilesPerImage
    }
}

public struct RoomWall: Sendable, Equatable {
    public var finish: RoomFinish
    public var openings: [WallOpening]

    public init(finish: RoomFinish, openings: [WallOpening] = []) {
        self.finish = finish
        self.openings = openings
    }
}

public struct RoomLayout: Sendable, Equatable {
    /// Inside bounds of a cutaway room with an open front, left side and ceiling.
    public var min, max: Vec3
    public var slabThickness, wallThickness: Double
    public var floor: RoomFinish
    public var backWall, rightWall: RoomWall

    public init(min: Vec3, max: Vec3, slabThickness: Double, wallThickness: Double, floor: RoomFinish,
                backWall: RoomWall, rightWall: RoomWall) {
        self.min = min
        self.max = max
        self.slabThickness = slabThickness
        self.wallThickness = wallThickness
        self.floor = floor
        self.backWall = backWall
        self.rightWall = rightWall
    }

    /// Sets the scene's box to the room's inside bounds, so the baked light and reflections
    /// cover exactly the room the shell draws.
    public func setBounds(of environment: inout SceneEnvironment) {
        environment.roomMin = SIMD3<Float>(min)
        environment.roomMax = SIMD3<Float>(max)
    }

    /// The shell: a scene object's drawing.
    public func draw(into b: inout MeshBuilder) {
        let wall = wallThickness, slab = slabThickness
        let width = max.x - min.x, depth = max.z - min.z
        var uv: [4 of SIMD2<Double>] = .init(repeating: .zero)
        if floor.texture != nil {
            let u = (width / floor.repeatU).rounded(.up), v = (depth / floor.repeatV).rounded(.up)
            uv[0].x = u - width / floor.repeatU
            uv[3].x = uv[0].x
            uv[1].x = u + wall / floor.repeatU
            uv[2].x = uv[1].x
            uv[0].y = v - depth / floor.repeatV
            uv[1].y = uv[0].y
            uv[2].y = v + wall / floor.repeatV
            uv[3].y = uv[2].y
        }
        b.color(floor.tint)
        shellBox(&b, from: Vec3(min.x, min.y - slab, min.z - wall), to: Vec3(max.x + wall, min.y, max.z),
                 inside: .top, finish: floor, uv: uv)

        b.color(backWall.finish.tint)
        wallPiece(&b, right: false, finish: backWall.finish, start: min.x, end: max.x, bottom: min.y, top: max.y,
                  openings: backWall.openings[...])
        b.color(rightWall.finish.tint)
        wallPiece(&b, right: true, finish: rightWall.finish, start: min.z - wall, end: max.z, bottom: min.y,
                  top: max.y, openings: rightWall.openings[...])
    }

    /// A slab or wall box whose `inside` face takes the finish; its other faces are matte.
    private func shellBox(_ b: inout MeshBuilder, from low: Vec3, to high: Vec3, inside: BoxFace, finish: RoomFinish,
                          uv: [4 of SIMD2<Double>]) {
        b.withSavedTransform { b in
            let center = (low + high) * 0.5, size = high - low
            b.translate(center)
            for face in BoxFace.allCases {
                let interior = face == inside
                let texture = interior ? finish.texture : nil
                if texture != nil && finish.tiled {
                    b.beginTile(floor: inside == .top,
                                join: Vec3(max.x - center.x, min.y - center.y, min.z - center.z),
                                floorTilesPerSide: finish.floorTilesPerImage)
                } else {
                    b.beginSurfaceMaterial(interior ? finish.material : .matte)
                }
                if let texture {
                    b.enable(.texture2D)
                    b.bindTexture(texture)
                }
                b.boxFace(face, width: size.x, height: size.y, depth: size.z, uv: texture != nil ? uv : nil)
                if texture != nil { b.disable(.texture2D) }
                b.endMaterial()
            }
        }
    }

    /// A wall from `start` to `end` along it and `bottom` to `top`, split around its openings.
    /// Texture coordinates come from the uncut wall, so tile joints continue across every piece.
    private func wallPiece(_ b: inout MeshBuilder, right: Bool, finish: RoomFinish, start: Double, end: Double,
                           bottom: Double, top: Double, openings: ArraySlice<WallOpening>) {
        if start >= end || bottom >= top { return }
        for index in openings.indices {
            let opening = openings[index]
            let left = Swift.max(start, opening.along - opening.width / 2)
            let rightEdge = Swift.min(end, opening.along + opening.width / 2)
            let sill = Swift.max(bottom, opening.y - opening.height / 2)
            let head = Swift.min(top, opening.y + opening.height / 2)
            if left >= rightEdge || sill >= head { continue }
            let remaining = openings[(index + 1)...]
            wallPiece(&b, right: right, finish: finish, start: start, end: left, bottom: bottom, top: top,
                      openings: remaining)
            wallPiece(&b, right: right, finish: finish, start: rightEdge, end: end, bottom: bottom, top: top,
                      openings: remaining)
            wallPiece(&b, right: right, finish: finish, start: left, end: rightEdge, bottom: bottom, top: sill,
                      openings: remaining)
            wallPiece(&b, right: right, finish: finish, start: left, end: rightEdge, bottom: head, top: top,
                      openings: remaining)
            return
        }

        let wall = wallThickness
        var uv: [4 of SIMD2<Double>] = .init(repeating: .zero)
        if finish.texture != nil {
            let backU = ((max.x - min.x) / finish.repeatU).rounded(.up)
            let u0 = right ? (max.z - end - wall) / finish.repeatU : backU - (max.x - start) / finish.repeatU
            let u1 = right ? (max.z - start - wall) / finish.repeatU : backU - (max.x - end) / finish.repeatU
            let v0 = (bottom - min.y) / finish.repeatV
            let v1 = (top - min.y) / finish.repeatV
            uv = [SIMD2(u0, v0), SIMD2(u1, v0), SIMD2(u1, v1), SIMD2(u0, v1)]
        }
        if right {
            shellBox(&b, from: Vec3(max.x, bottom, start), to: Vec3(max.x + wall, top, end), inside: .left,
                     finish: finish, uv: uv)
        } else {
            shellBox(&b, from: Vec3(start, bottom, min.z - wall), to: Vec3(end, top, min.z), inside: .front,
                     finish: finish, uv: uv)
        }
    }
}
