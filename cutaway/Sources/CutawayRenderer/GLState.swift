// The reference's fixed-function matrix state, in the precision GL keeps it: Float matrices on
// the stack, built by GLU from Double arguments. The bake's views are cube faces (gluLookAt along
// an axis) under gluPerspective, so their matrices are exact; movable objects multiply their
// placement on top, as the reference's `place` callbacks do.

public import CutawayScene
public import CutawayShaderTypes
#if canImport(Darwin)
internal import Darwin
#else
internal import Glibc
#endif

/// A 4×4 matrix in GL's column-major layout, in Float as GL's matrix stack holds it.
public struct GLMatrix: Sendable, Equatable {
    /// Columns.
    public var c0, c1, c2, c3: SIMD4<Float>

    public init(_ c0: SIMD4<Float>, _ c1: SIMD4<Float>, _ c2: SIMD4<Float>, _ c3: SIMD4<Float>) {
        self.c0 = c0
        self.c1 = c1
        self.c2 = c2
        self.c3 = c3
    }

    public static let identity = GLMatrix(SIMD4(1, 0, 0, 0), SIMD4(0, 1, 0, 0), SIMD4(0, 0, 1, 0), SIMD4(0, 0, 0, 1))

    /// A Double transform as `glMultMatrixd` stores it.
    public init(_ t: Transform) {
        func column(_ c: Int) -> SIMD4<Float> {
            SIMD4(Float(t[0, c]), Float(t[1, c]), Float(t[2, c]), Float(t[3, c]))
        }
        self.init(column(0), column(1), column(2), column(3))
    }

    public subscript(row: Int, column: Int) -> Float {
        switch column {
        case 0: c0[row]
        case 1: c1[row]
        case 2: c2[row]
        default: c3[row]
        }
    }

    /// `self × other`, as `glMultMatrix` composes onto the current matrix.
    public static func * (a: GLMatrix, b: GLMatrix) -> GLMatrix {
        func column(_ v: SIMD4<Float>) -> SIMD4<Float> {
            var out = a.c0 * v.x
            out += a.c1 * v.y
            out += a.c2 * v.z
            out += a.c3 * v.w
            return out
        }
        return GLMatrix(column(b.c0), column(b.c1), column(b.c2), column(b.c3))
    }

    /// A point (w = 1) through the matrix.
    public func point(_ p: SIMD3<Float>) -> SIMD3<Float> {
        var out = c0 * p.x
        out += c1 * p.y
        out += c2 * p.z
        out += c3
        return SIMD3(out.x, out.y, out.z)
    }

    /// GL's normal matrix: the inverse transpose of the upper 3×3, as columns.
    public var normalMatrix: (SIMD3<Float>, SIMD3<Float>, SIMD3<Float>) {
        let a = Double(self[0, 0]), b = Double(self[0, 1]), c = Double(self[0, 2])
        let d = Double(self[1, 0]), e = Double(self[1, 1]), f = Double(self[1, 2])
        let g = Double(self[2, 0]), h = Double(self[2, 1]), i = Double(self[2, 2])
        let det = a * (e * i - f * h) - b * (d * i - f * g) + c * (d * h - e * g)
        // The inverse transpose's columns are the inverse's rows.
        let r0 = SIMD3((e * i - f * h) / det, (c * h - b * i) / det, (b * f - c * e) / det)
        let r1 = SIMD3((f * g - d * i) / det, (a * i - c * g) / det, (c * d - a * f) / det)
        let r2 = SIMD3((d * h - e * g) / det, (b * g - a * h) / det, (a * e - b * d) / det)
        // Column j of the inverse transpose = row j of the inverse.
        return (SIMD3(Float(r0.x), Float(r0.y), Float(r0.z)), SIMD3(Float(r1.x), Float(r1.y), Float(r1.z)),
                SIMD3(Float(r2.x), Float(r2.y), Float(r2.z)))
    }

    /// `gluPerspective`: GLU computes in Double and GL stores the result in Float.
    public static func perspective(fovy: Double, aspect: Double, near: Double, far: Double) -> GLMatrix {
        let radians = fovy / 2 * 3.14159265358979323846 / 180
        let deltaZ = far - near
        let sine = sin(radians)
        let cotangent = cos(radians) / sine
        return GLMatrix(
            SIMD4(Float(cotangent / aspect), 0, 0, 0), SIMD4(0, Float(cotangent), 0, 0),
            SIMD4(0, 0, Float(-(far + near) / deltaZ), -1), SIMD4(0, 0, Float(-2 * near * far / deltaZ), 0))
    }

    /// The transforms a draw under this modelview and `projection` reads: GL's modelview,
    /// modelview-projection and normal matrix.
    public func transform(projection: GLMatrix) -> CutawayTransform {
        let mvp = projection * self
        let n = normalMatrix
        var t = CutawayTransform()
        t.modelView = cw_float4x4(columns: (c0, c1, c2, c3))
        t.modelViewProjection = cw_float4x4(columns: (mvp.c0, mvp.c1, mvp.c2, mvp.c3))
        t.normalMatrix = (SIMD4(n.0, 0), SIMD4(n.1, 0), SIMD4(n.2, 0))
        return t
    }
}

/// The six cube faces as the reference renders them (render_light.c's `cubeDirections` and
/// `cubeUp`): +X, −X, +Y, −Y, +Z, −Z, each with the up vector that puts its texels where a
/// cube-map lookup expects them.
public enum CubeFace: Int, CaseIterable, Sendable {
    case positiveX, negativeX, positiveY, negativeY, positiveZ, negativeZ

    public var forward: SIMD3<Float> {
        switch self {
        case .positiveX: SIMD3(1, 0, 0)
        case .negativeX: SIMD3(-1, 0, 0)
        case .positiveY: SIMD3(0, 1, 0)
        case .negativeY: SIMD3(0, -1, 0)
        case .positiveZ: SIMD3(0, 0, 1)
        case .negativeZ: SIMD3(0, 0, -1)
        }
    }

    public var up: SIMD3<Float> {
        switch self {
        case .positiveX, .negativeX, .positiveZ, .negativeZ: SIMD3(0, -1, 0)
        case .positiveY: SIMD3(0, 0, 1)
        case .negativeY: SIMD3(0, 0, -1)
        }
    }

    /// forward × up: the direction of the face's texel columns.
    public var right: SIMD3<Float> {
        let f = forward, u = up
        return SIMD3(f.y * u.z - f.z * u.y, f.z * u.x - f.x * u.z, f.x * u.y - f.y * u.x)
    }

    /// `lookAtCubeFace`: `gluLookAt` from `center` along the face. With an axis-aligned view,
    /// GLU's Float rotation is exact, and the translation is the center's components.
    public func view(from center: SIMD3<Float>) -> GLMatrix {
        let side = right, u = up, f = forward
        // Rows: side, up, −forward; then the translation by −center.
        let rotation = GLMatrix(
            SIMD4(side.x, u.x, -f.x, 0), SIMD4(side.y, u.y, -f.y, 0), SIMD4(side.z, u.z, -f.z, 0), SIMD4(0, 0, 0, 1))
        let translation = GLMatrix(
            SIMD4(1, 0, 0, 0), SIMD4(0, 1, 0, 0), SIMD4(0, 0, 1, 0), SIMD4(-center.x, -center.y, -center.z, 1))
        return rotation * translation
    }
}
