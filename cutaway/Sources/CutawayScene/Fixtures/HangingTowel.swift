// A towel folded over a rod, its two drops rippling (hanging_towel.c).

#if canImport(Darwin)
internal import Darwin
#else
internal import Glibc
#endif

extension MeshBuilder {
    /// A towel `width` wide and `thickness` thick hanging over `rod`.
    public mutating func hangingTowel(on rod: BarRod, width: Double, thickness: Double) {
        let innerRadius = rod.radius + 0.002
        let left = -width / 2, right = width / 2
        let rear = TowelProfile.points - 1
        let outer = TowelProfile(radius: innerRadius + thickness)
        var inner = TowelProfile(radius: innerRadius)
        for i in 0..<TowelProfile.points { inner.vertices[i].normal = inner.vertices[i].normal * -1 }

        func quad(_ b: inout MeshBuilder, _ corners: [4 of TowelVertex]) {
            for i in 0..<4 {
                b.normal(corners[i].normal)
                b.vertex(corners[i].position)
            }
        }
        func edgeQuad(_ b: inout MeshBuilder, _ corners: [4 of TowelVertex], normal: Vec3) {
            var corners = corners
            for i in 0..<4 { corners[i].normal = normal }
            quad(&b, corners)
        }
        func at(_ profile: TowelProfile, _ i: Int, _ x: Double) -> TowelVertex {
            profile.vertices[i].at(x: x, width: width)
        }

        withSavedTransform { b in
            b.apply(rod.placement)
            b.beginSurfaceMaterial(.matte)
            b.color(0.91, 0.88, 0.82)
            b.primitive(.quads) { b in
                for strip in 0..<TowelProfile.widthSegments {
                    let x0 = left + width * Double(strip) / Double(TowelProfile.widthSegments)
                    let x1 = left + width * Double(strip + 1) / Double(TowelProfile.widthSegments)
                    for i in 0..<rear {
                        let next = i + 1
                        quad(&b, [at(outer, i, x0), at(outer, i, x1), at(outer, next, x1), at(outer, next, x0)])
                        quad(&b, [at(inner, i, x1), at(inner, i, x0), at(inner, next, x0), at(inner, next, x1)])
                    }
                    edgeQuad(&b, [at(outer, 0, x0), at(inner, 0, x0), at(inner, 0, x1), at(outer, 0, x1)],
                             normal: Vec3(0, -1, 0))
                    edgeQuad(&b, [at(inner, rear, x0), at(outer, rear, x0), at(outer, rear, x1), at(inner, rear, x1)],
                             normal: Vec3(0, -1, 0))
                }
                for i in 0..<rear {
                    let next = i + 1
                    edgeQuad(&b, [at(outer, i, left), at(outer, next, left), at(inner, next, left), at(inner, i, left)],
                             normal: Vec3(-1, 0, 0))
                    edgeQuad(&b, [at(outer, next, right), at(outer, i, right), at(inner, i, right), at(inner, next, right)],
                             normal: Vec3(1, 0, 0))
                }
            }
            b.endMaterial()
        }
    }
}

private struct TowelVertex {
    var position: Vec3
    var normal: Vec3

    static let frontDrop = 2.05, rearDrop = 1.62

    /// This profile point at `x` across the towel: the drops ripple, fading toward the rod.
    func at(x: Double, width: Double) -> TowelVertex {
        var sample = self
        sample.position.x = x
        if sample.position.y < 0 {
            let drop = sample.position.z > 0 ? Self.frontDrop : Self.rearDrop
            let phase = 720 * (x / width + 0.5)
            let amplitude = 0.055
            let fade = -sample.position.y / drop
            let slopeX = amplitude * fade * (4 * acos(-1.0) / width) * cosDegrees(phase)
            let slopeY = -amplitude / drop * sinDegrees(phase)
            sample.position.z += amplitude * fade * sinDegrees(phase)
            sample.normal = normalize(Vec3(-slopeX, -slopeY, 1)) * sample.normal.z
        }
        return sample
    }
}

/// The towel's cross-section: the front drop, the fold over the rod, the rear drop.
private struct TowelProfile {
    static let foldSegments = 12
    static let points = foldSegments + 3
    static let widthSegments = 32

    var vertices: [15 of TowelVertex]

    init(radius: Double) {
        vertices = .init(repeating: TowelVertex(position: .zero, normal: .zero))
        for sample in 0...Self.foldSegments {
            let angle = 180.0 * Double(sample) / Double(Self.foldSegments)
            let radial = Vec3(0, sinDegrees(angle), cosDegrees(angle))
            vertices[sample + 1] = TowelVertex(position: radial * radius, normal: radial)
        }
        vertices[0] = vertices[1]
        vertices[0].position.y = -TowelVertex.frontDrop
        vertices[Self.points - 1] = vertices[Self.points - 2]
        vertices[Self.points - 1].position.y = -TowelVertex.rearDrop
    }
}
