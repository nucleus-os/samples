// The primitive shapes the fixtures are made of (shapes.c), vertex for vertex.

/// The six faces of a box.
public enum BoxFace: Int, CaseIterable, Sendable {
    case top, bottom, front, back, left, right
}

/// Integer degree steps the curved shapes are tessellated at (common.h).
public let angleStep = 3
public let fullTurn = 360

extension MeshBuilder {
    /// The lower half of an ellipsoid `width` × `length` across and `depth` deep, facing out or,
    /// when `inward`, in.
    public mutating func basinHemisphere(width: Double, depth: Double, length: Double, inward: Bool) {
        func vertex(_ b: inout MeshBuilder, _ longitude: Int, _ latitude: Int) {
            let point = Vec3(cosDegrees(Double(longitude)) * cosDegrees(Double(latitude)), sinDegrees(Double(latitude)),
                             sinDegrees(Double(longitude)) * cosDegrees(Double(latitude)))
            b.normal(point * (inward ? -1 : 1))
            b.vertex(point)
        }
        withSavedTransform { b in
            b.scale(width / 2, depth, length / 2)
            for latitude in stride(from: -90, to: 0, by: angleStep) {
                b.primitive(.quadStrip) { b in
                    for longitude in stride(from: 0, through: fullTurn, by: angleStep) {
                        vertex(&b, longitude, latitude + (inward ? angleStep : 0))
                        vertex(&b, longitude, latitude + (inward ? 0 : angleStep))
                    }
                }
            }
        }
    }

    /// One face of a box centered at the origin, with texture coordinates in winding order.
    public mutating func boxFace(_ face: BoxFace, width: Double, height: Double, depth: Double, uv: [4 of SIMD2<Double>]? = nil) {
        let w = width / 2, h = height / 2, d = depth / 2
        let corners: [8 of Vec3] = [
            Vec3(-w, -h, -d), Vec3(w, -h, -d), Vec3(w, h, -d), Vec3(-w, h, -d),
            Vec3(-w, -h, d), Vec3(w, -h, d), Vec3(w, h, d), Vec3(-w, h, d),
        ]
        let faces: [6 of [4 of Int]] = [[7, 6, 2, 3], [0, 1, 5, 4], [4, 5, 6, 7], [1, 0, 3, 2], [0, 4, 7, 3], [5, 1, 2, 6]]
        let normals: [6 of Vec3] = [Vec3(0, 1, 0), Vec3(0, -1, 0), Vec3(0, 0, 1), Vec3(0, 0, -1), Vec3(-1, 0, 0), Vec3(1, 0, 0)]
        primitive(.quads) { b in
            b.normal(normals[face.rawValue])
            for vertex in 0..<4 {
                if let uv { b.texCoord(uv[vertex].x, uv[vertex].y) }
                b.vertex(corners[faces[face.rawValue][vertex]])
            }
        }
    }

    /// A box centered at `x, y, z`.
    public mutating func box(_ x: Double, _ y: Double, _ z: Double, width: Double, height: Double, depth: Double) {
        withSavedTransform { b in
            b.translate(x, y, z)
            for face in BoxFace.allCases { b.boxFace(face, width: width, height: height, depth: depth) }
        }
    }

    /// A box with `texture` mapped on each face from one corner, one image per `repeatSize`
    /// units. U runs along the width (the depth on the left and right faces), V up the height
    /// (along the depth on top and bottom).
    public mutating func texturedBox(_ texture: TextureName, repeatSize: Double, _ x: Double, _ y: Double, _ z: Double,
                                     width: Double, height: Double, depth: Double) {
        withSavedTransform { b in
            b.translate(x, y, z)
            b.enable(.texture2D)
            b.bindTexture(texture)
            for face in BoxFace.allCases {
                let u = (face == .left || face == .right ? depth : width) / repeatSize
                let v = (face == .top || face == .bottom ? depth : height) / repeatSize
                b.boxFace(face, width: width, height: height, depth: depth,
                          uv: [SIMD2(0, 0), SIMD2(u, 0), SIMD2(u, v), SIMD2(0, v)])
            }
            b.disable(.texture2D)
        }
    }

    public mutating func box(from min: Vec3, to max: Vec3) {
        let center = (min + max) * 0.5, size = max - min
        box(center.x, center.y, center.z, width: size.x, height: size.y, depth: size.z)
    }

    public mutating func texturedBox(_ texture: TextureName, repeatSize: Double, from min: Vec3, to max: Vec3) {
        let center = (min + max) * 0.5, size = max - min
        texturedBox(texture, repeatSize: repeatSize, center.x, center.y, center.z, width: size.x, height: size.y, depth: size.z)
    }

    /// A box with rounded vertical corners and rounded top and bottom edges, narrowing toward
    /// the top by `taper`.
    public mutating func roundedBox(_ x: Double, _ y: Double, _ z: Double, width: Double, height: Double, depth: Double,
                                    cornerRadius: Double, edgeRadius: Double, taper: Double) {
        let corner = min(cornerRadius, min(width, depth) / 2)
        let box = RoundedBox(halfWidth: width / 2, halfHeight: height / 2, halfDepth: depth / 2,
                             corner: corner, edge: min(edgeRadius, min(corner, height / 2)), taper: taper)
        let last = RoundedBox.profileCount - 1
        let ringSteps = RoundedBox.cornerSteps + 1
        withSavedTransform { b in
            b.translate(x, y, z)
            for profile in 0..<last {
                b.primitive(.quadStrip) { b in
                    for cornerIndex in 0...4 {
                        for step in 0...(cornerIndex < 4 ? RoundedBox.cornerSteps : 0) {
                            box.vertex(&b, profile: profile, corner: cornerIndex % 4, step: step)
                            box.vertex(&b, profile: profile + 1, corner: cornerIndex % 4, step: step)
                        }
                    }
                }
            }
            for side in [-1, 1] {
                let profile = side > 0 ? last : 0
                b.primitive(.triangleFan) { b in
                    b.normal(0, Double(side), 0)
                    b.vertex(0, Double(side) * box.halfHeight, 0)
                    box.vertex(&b, profile: profile, corner: 0, step: 0)
                    for i in 0..<(4 * ringSteps - 1) {
                        let index = side > 0 ? 4 * ringSteps - i - 1 : i + 1
                        box.vertex(&b, profile: profile, corner: index / ringSteps, step: index % ringSteps)
                    }
                    box.vertex(&b, profile: profile, corner: 0, step: 0)
                }
            }
        }
    }

    /// A box with chamfered edges and corners that catch the light (drawer pulls, brackets).
    public mutating func hardwareBox(_ x: Double, _ y: Double, _ z: Double, width: Double, height: Double, depth: Double) {
        let half: [3 of Double] = [width / 2, height / 2, depth / 2]
        let bevel = min(0.032, 0.36 * min(half[0], min(half[1], half[2])))
        let ring: [4 of SIMD2<Int>] = [SIMD2(-1, -1), SIMD2(1, -1), SIMD2(1, 1), SIMD2(-1, 1)]
        func vertex(_ b: inout MeshBuilder, _ signs: SIMD3<Int>, outerAxis: Int) {
            var v = Vec3.zero
            for axis in 0..<3 { v[axis] = Double(signs[axis]) * (half[axis] - (axis == outerAxis ? 0 : bevel)) }
            b.vertex(v)
        }
        withSavedTransform { b in
            b.translate(x, y, z)
            b.primitive(.quads) { b in
                for axis in 0..<3 {
                    let u = (axis + 1) % 3, v = (axis + 2) % 3
                    for side in [-1, 1] {
                        var normal = Vec3.zero
                        var signs = SIMD3<Int>.zero
                        normal[axis] = Double(side)
                        signs[axis] = side
                        b.normal(normal)
                        for corner in 0..<4 {
                            signs[u] = ring[corner].x
                            signs[v] = side * ring[corner].y
                            vertex(&b, signs, outerAxis: axis)
                        }
                    }
                    // The edge along `axis`, between the faces whose normals are along u and v.
                    for edge in 0..<4 {
                        var normal = Vec3.zero
                        var signs = SIMD3<Int>.zero
                        signs[u] = ring[edge].x
                        signs[v] = ring[edge].y
                        normal[u] = Double(signs[u]) * 0.70710678
                        normal[v] = Double(signs[v]) * 0.70710678
                        b.normal(normal)
                        signs[axis] = -signs[u] * signs[v]
                        vertex(&b, signs, outerAxis: u)
                        vertex(&b, signs, outerAxis: v)
                        signs[axis] = -signs[axis]
                        vertex(&b, signs, outerAxis: v)
                        vertex(&b, signs, outerAxis: u)
                    }
                }
            }
            b.primitive(.triangles) { b in
                for corner in 0..<8 {
                    let signs = SIMD3(corner & 1 != 0 ? 1 : -1, corner & 2 != 0 ? 1 : -1, corner & 4 != 0 ? 1 : -1)
                    b.normal(Double(signs.x) * 0.57735027, Double(signs.y) * 0.57735027, Double(signs.z) * 0.57735027)
                    let positive = signs.x * signs.y * signs.z > 0
                    vertex(&b, signs, outerAxis: 0)
                    vertex(&b, signs, outerAxis: positive ? 1 : 2)
                    vertex(&b, signs, outerAxis: positive ? 2 : 1)
                }
            }
        }
    }

    /// A closed cylinder centered at `x, y, z`, along +Y when `vertical`, else +Z.
    public mutating func cappedCylinder(_ x: Double, _ y: Double, _ z: Double, radius: Double, length: Double, vertical: Bool) {
        withSavedTransform { b in
            b.translate(x, y, z)
            if vertical { b.rotate(degrees: -90, 1, 0, 0) }
            b.translate(0, 0, -length / 2)
            b.disk(inner: 0, outer: radius, slices: 32, loops: 1, inside: true)
            b.cylinder(base: radius, top: radius, height: length, slices: 32, stacks: 1)
            b.translate(0, 0, length)
            b.disk(inner: 0, outer: radius, slices: 32, loops: 1)
        }
    }

    /// A capped cylinder from `start` to `end` along its axis (+Y when `vertical`, else +Z).
    public mutating func cappedCylinder(from start: Vec3, to end: Double, radius: Double, vertical: Bool) {
        var start = start
        let length = end - (vertical ? start.y : start.z)
        if vertical { start.y += length / 2 } else { start.z += length / 2 }
        cappedCylinder(start.x, start.y, start.z, radius: radius, length: length, vertical: vertical)
    }
}

private struct RoundedBox {
    static let cornerSteps = 10
    static let edgeSteps = 6
    static let profileCount = 2 * edgeSteps + 2

    var halfWidth, halfHeight, halfDepth, corner, edge, taper: Double

    func vertex(_ b: inout MeshBuilder, profile: Int, corner index: Int, step: Int) {
        let top = profile > Self.edgeSteps
        let edgeStep = top ? profile - Self.edgeSteps - 1 : Self.edgeSteps - profile
        let elevation = 90.0 * Double(edgeStep) / Double(Self.edgeSteps)
        let side: Double = top ? 1 : -1
        let y = side * (halfHeight - edge * (1 - sinDegrees(elevation)))
        let inset = edge * (1 - cosDegrees(elevation))
        let scale = 1 - taper * (halfHeight - y) / (2 * halfHeight)
        let angle = Double(index) * 90.0 + 90.0 * Double(step) / Double(Self.cornerSteps)
        let sx: [4 of Double] = [1, -1, -1, 1], sz: [4 of Double] = [1, 1, -1, -1]
        let nx = cosDegrees(angle), nz = sinDegrees(angle)
        let x = sx[index] * (halfWidth - corner) + nx * (corner - inset)
        let z = sz[index] * (halfDepth - corner) + nz * (corner - inset)
        let slope = taper / (2 * halfHeight)
        b.normal(nx * cosDegrees(elevation), side * sinDegrees(elevation) - slope * cosDegrees(elevation) * (nx * x + nz * z),
                 nz * cosDegrees(elevation))
        b.vertex(scale * x, y, scale * z)
    }
}
