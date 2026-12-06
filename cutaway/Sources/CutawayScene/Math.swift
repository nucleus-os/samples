// The reference's arithmetic, kept exact: its degree trig, its vector helpers and GL's matrix
// operations, all in Double, so every world-space value equals the reference's.

#if canImport(Darwin)
internal import Darwin
#else
internal import Glibc
#endif

public typealias Vec3 = SIMD3<Double>

/// The reference's `Cos` (CSCIx229.h): degrees through 3.14159265 / 180, not π / 180. Every
/// angle the scene modules take in degrees goes through it, so the port must too.
public func cosDegrees(_ degrees: Double) -> Double { cos(3.14159265 / 180 * degrees) }
/// The reference's `Sin`.
public func sinDegrees(_ degrees: Double) -> Double { sin(3.14159265 / 180 * degrees) }

public func dot(_ a: Vec3, _ b: Vec3) -> Double { a.x * b.x + a.y * b.y + a.z * b.z }

public func cross(_ a: Vec3, _ b: Vec3) -> Vec3 {
    Vec3(a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x)
}

public func length(_ v: Vec3) -> Double { dot(v, v).squareRoot() }

/// Unit length, or `v` itself when it is zero (vec3.h's normalize).
public func normalize(_ v: Vec3) -> Vec3 {
    let magnitude = length(v)
    return magnitude > 0 ? Vec3(v.x / magnitude, v.y / magnitude, v.z / magnitude) : v
}

/// anim.h's smoothstep over 0...1.
public func smoothstep(_ t: Double) -> Double {
    let t = max(0, min(1, t))
    return t * t * (3 - 2 * t)
}

/// A 4×4 transform in OpenGL's column-major layout, composed the way the fixed-function matrix
/// stack composes it: every operation multiplies on the right.
public struct Transform: Sendable, Equatable {
    public var columns: (SIMD4<Double>, SIMD4<Double>, SIMD4<Double>, SIMD4<Double>)

    public init(_ c0: SIMD4<Double>, _ c1: SIMD4<Double>, _ c2: SIMD4<Double>, _ c3: SIMD4<Double>) {
        columns = (c0, c1, c2, c3)
    }

    /// From 16 values in column-major order (`glMultMatrixd`'s layout).
    public init(columnMajor m: [16 of Double]) {
        self.init(SIMD4(m[0], m[1], m[2], m[3]), SIMD4(m[4], m[5], m[6], m[7]),
                  SIMD4(m[8], m[9], m[10], m[11]), SIMD4(m[12], m[13], m[14], m[15]))
    }

    public static let identity = Transform(SIMD4(1, 0, 0, 0), SIMD4(0, 1, 0, 0), SIMD4(0, 0, 1, 0), SIMD4(0, 0, 0, 1))

    public static func == (a: Transform, b: Transform) -> Bool {
        a.columns.0 == b.columns.0 && a.columns.1 == b.columns.1 && a.columns.2 == b.columns.2
            && a.columns.3 == b.columns.3
    }

    /// Element at `row`, `column`.
    public subscript(row: Int, column: Int) -> Double {
        switch column {
        case 0: columns.0[row]
        case 1: columns.1[row]
        case 2: columns.2[row]
        default: columns.3[row]
        }
    }

    /// The 16 values in column-major order.
    public var columnMajor: [16 of Double] {
        var out: [16 of Double] = .init(repeating: 0)
        for column in 0..<4 { for row in 0..<4 { out[column * 4 + row] = self[row, column] } }
        return out
    }

    public static func * (a: Transform, b: Transform) -> Transform {
        func column(_ c: SIMD4<Double>) -> SIMD4<Double> {
            a.columns.0 * c.x + a.columns.1 * c.y + a.columns.2 * c.z + a.columns.3 * c.w
        }
        return Transform(column(b.columns.0), column(b.columns.1), column(b.columns.2), column(b.columns.3))
    }

    public static func translation(_ x: Double, _ y: Double, _ z: Double) -> Transform {
        Transform(SIMD4(1, 0, 0, 0), SIMD4(0, 1, 0, 0), SIMD4(0, 0, 1, 0), SIMD4(x, y, z, 1))
    }

    public static func scaling(_ x: Double, _ y: Double, _ z: Double) -> Transform {
        Transform(SIMD4(x, 0, 0, 0), SIMD4(0, y, 0, 0), SIMD4(0, 0, z, 0), SIMD4(0, 0, 0, 1))
    }

    /// `glRotated`: `degrees` about the axis (normalized here), counter-clockwise looking down it.
    public static func rotation(degrees: Double, axis: Vec3) -> Transform {
        let a = normalize(axis)
        let radians = degrees * .pi / 180
        let c = cos(radians), s = sin(radians), t = 1 - c
        return Transform(
            SIMD4(t * a.x * a.x + c, t * a.x * a.y + s * a.z, t * a.x * a.z - s * a.y, 0),
            SIMD4(t * a.x * a.y - s * a.z, t * a.y * a.y + c, t * a.y * a.z + s * a.x, 0),
            SIMD4(t * a.x * a.z + s * a.y, t * a.y * a.z - s * a.x, t * a.z * a.z + c, 0),
            SIMD4(0, 0, 0, 1))
    }

    public func point(_ p: Vec3) -> Vec3 {
        let v = columns.0 * p.x + columns.1 * p.y + columns.2 * p.z + columns.3
        return Vec3(v.x, v.y, v.z)
    }

    public func direction(_ d: Vec3) -> Vec3 {
        let v = columns.0 * d.x + columns.1 * d.y + columns.2 * d.z
        return Vec3(v.x, v.y, v.z)
    }

    /// The inverse transpose of the upper 3×3, which carries normals: rows of the result.
    public var normalMatrix: (Vec3, Vec3, Vec3) {
        let a = self[0, 0], b = self[0, 1], c = self[0, 2]
        let d = self[1, 0], e = self[1, 1], f = self[1, 2]
        let g = self[2, 0], h = self[2, 1], i = self[2, 2]
        let det = a * (e * i - f * h) - b * (d * i - f * g) + c * (d * h - e * g)
        // Rows of the inverse transpose are the inverse's columns.
        return (Vec3((e * i - f * h) / det, (f * g - d * i) / det, (d * h - e * g) / det),
                Vec3((c * h - b * i) / det, (a * i - c * g) / det, (b * g - a * h) / det),
                Vec3((b * f - c * e) / det, (c * d - a * f) / det, (a * e - b * d) / det))
    }

    /// A normal carried by this transform, unit length (zero stays zero).
    public func normal(_ n: Vec3) -> Vec3 {
        let m = normalMatrix
        return normalize(Vec3(dot(m.0, n), dot(m.1, n), dot(m.2, n)))
    }
}
