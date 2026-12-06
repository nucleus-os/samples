// The mirror pass's view math, from render.c: drawMirrorReflection's reflection matrix,
// clipProjectionToMirror's oblique near plane (Lengyel, "Oblique View Frustum Depth Projection
// and Clipping", 2005) and scissorMirror's window rectangle. The reference reads its matrices
// back from GL; these take them as values and do the same arithmetic in Double.

#if canImport(Darwin)
internal import Darwin
#else
internal import Glibc
#endif

/// Where the mirror pass draws, in GL window pixels: origin at the window's bottom-left
/// corner, y up.
public struct MirrorScissor: Sendable, Equatable {
    public var x, y, width, height: Int

    public init(x: Int, y: Int, width: Int, height: Int) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }
}

extension Mirror {
    /// The reflection through the glass's plane, which the mirror pass multiplies onto the
    /// camera's view.
    public var reflection: Transform {
        let n = normal
        let offset = n * (2 * dot(n, corners[0]))
        return Transform(
            SIMD4(1 - 2 * n.x * n.x, -2 * n.x * n.y, -2 * n.x * n.z, 0),
            SIMD4(-2 * n.y * n.x, 1 - 2 * n.y * n.y, -2 * n.y * n.z, 0),
            SIMD4(-2 * n.z * n.x, -2 * n.z * n.y, 1 - 2 * n.z * n.z, 0),
            SIMD4(offset.x, offset.y, offset.z, 1))
    }

    /// The view the reflected room draws with: the camera's view times the reflection. Its
    /// winding is mirrored, so the pass draws with clockwise front faces.
    public func reflectedView(_ view: Transform) -> Transform { view * reflection }

    /// `projection` with its near plane moved onto the glass, keeping the side the normal faces,
    /// and its far plane tilted the same way so the old view volume stays inside it. Depth is −1
    /// on the glass. `reflectedView` is `reflectedView(_:)` of the camera's view. Unchanged when
    /// no part of the view lies beyond the glass (the mirror faces away; its stencil then hides
    /// everything the pass draws) or the projection can't be inverted.
    public func obliqueProjection(reflectedView view: Transform, projection: Transform) -> Transform {
        // The reflected view is orthonormal, so its linear part also carries normals.
        let planeNormal = view.direction(normal)
        let eye = view.point(corners[0])
        let plane = SIMD4(planeNormal, -dot(planeNormal, eye))

        // gluUnProject of the eight NDC corners through the projection alone.
        guard let unproject = projection.inverse else { return projection }
        var scale = 0.0
        for corner in 0..<8 {
            let ndc = SIMD4<Double>(corner & 1 != 0 ? 1 : -1, corner & 2 != 0 ? 1 : -1, corner & 4 != 0 ? 1 : -1, 1)
            let h = unproject * ndc
            if h.w == 0 { return projection }
            let q = SIMD4(h.x / h.w, h.y / h.w, h.z / h.w, 1)
            let w = projection[3, 0] * q.x + projection[3, 1] * q.y + projection[3, 2] * q.z + projection[3, 3]
            let beyond = plane.x * q.x + plane.y * q.y + plane.z * q.z + plane.w
            if beyond > 0, w > 0, scale == 0 || 2 * w / beyond < scale {
                scale = 2 * w / beyond
            }
        }
        if scale <= 0 { return projection }
        // The new third row is scale × plane − the fourth row.
        var columns = [projection.columns.0, projection.columns.1, projection.columns.2, projection.columns.3]
        for column in 0..<4 {
            columns[column].z = scale * plane[column] - columns[column].w
        }
        return Transform(columns[0], columns[1], columns[2], columns[3])
    }

    /// The window rectangle the mirror pass is scissored to: the glass's projected bounds with
    /// padding for the neighbouring depth and background samples SSAO and refraction read.
    /// `view` is the camera's (unreflected) view. Nil when a corner doesn't project (w = 0):
    /// the reference then leaves the scissor test off.
    public func scissor(view: Transform, projection: Transform, windowWidth: Int, windowHeight: Int) -> MirrorScissor? {
        let width = Double(windowWidth), height = Double(windowHeight)
        var left = width, right = 0.0, bottom = height, top = 0.0
        for corner in 0..<4 {
            // gluProject with the viewport 0, 0, width, height.
            let p = corners[corner]
            let clip = projection * (view * SIMD4(p.x, p.y, p.z, 1))
            if clip.w == 0 { return nil }
            let x = (clip.x / clip.w * 0.5 + 0.5) * width
            let y = (clip.y / clip.w * 0.5 + 0.5) * height
            left = min(left, x)
            right = max(right, x)
            bottom = min(bottom, y)
            top = max(top, y)
        }
        let padding = ceil(max(32, 0.35 * projection[1, 1] * height + 4))
        let x = Int(max(0, floor(left - padding))), y = Int(max(0, floor(bottom - padding)))
        return MirrorScissor(x: x, y: y, width: Int(max(0, min(width, ceil(right + padding)) - Double(x))),
                             height: Int(max(0, min(height, ceil(top + padding)) - Double(y))))
    }
}

extension Transform {
    public static func * (m: Transform, v: SIMD4<Double>) -> SIMD4<Double> {
        m.columns.0 * v.x + m.columns.1 * v.y + m.columns.2 * v.z + m.columns.3 * v.w
    }

    /// The general inverse, or nil when the matrix is singular.
    public var inverse: Transform? {
        let m = columnMajor
        // Cofactors of the column-major matrix (the classic MESA gluInvertMatrix expansion).
        var inv: [16 of Double] = .init(repeating: 0)
        inv[0] = m[5] * m[10] * m[15] - m[5] * m[11] * m[14] - m[9] * m[6] * m[15] + m[9] * m[7] * m[14]
            + m[13] * m[6] * m[11] - m[13] * m[7] * m[10]
        inv[4] = -m[4] * m[10] * m[15] + m[4] * m[11] * m[14] + m[8] * m[6] * m[15] - m[8] * m[7] * m[14]
            - m[12] * m[6] * m[11] + m[12] * m[7] * m[10]
        inv[8] = m[4] * m[9] * m[15] - m[4] * m[11] * m[13] - m[8] * m[5] * m[15] + m[8] * m[7] * m[13]
            + m[12] * m[5] * m[11] - m[12] * m[7] * m[9]
        inv[12] = -m[4] * m[9] * m[14] + m[4] * m[10] * m[13] + m[8] * m[5] * m[14] - m[8] * m[6] * m[13]
            - m[12] * m[5] * m[10] + m[12] * m[6] * m[9]
        inv[1] = -m[1] * m[10] * m[15] + m[1] * m[11] * m[14] + m[9] * m[2] * m[15] - m[9] * m[3] * m[14]
            - m[13] * m[2] * m[11] + m[13] * m[3] * m[10]
        inv[5] = m[0] * m[10] * m[15] - m[0] * m[11] * m[14] - m[8] * m[2] * m[15] + m[8] * m[3] * m[14]
            + m[12] * m[2] * m[11] - m[12] * m[3] * m[10]
        inv[9] = -m[0] * m[9] * m[15] + m[0] * m[11] * m[13] + m[8] * m[1] * m[15] - m[8] * m[3] * m[13]
            - m[12] * m[1] * m[11] + m[12] * m[3] * m[9]
        inv[13] = m[0] * m[9] * m[14] - m[0] * m[10] * m[13] - m[8] * m[1] * m[14] + m[8] * m[2] * m[13]
            + m[12] * m[1] * m[10] - m[12] * m[2] * m[9]
        inv[2] = m[1] * m[6] * m[15] - m[1] * m[7] * m[14] - m[5] * m[2] * m[15] + m[5] * m[3] * m[14]
            + m[13] * m[2] * m[7] - m[13] * m[3] * m[6]
        inv[6] = -m[0] * m[6] * m[15] + m[0] * m[7] * m[14] + m[4] * m[2] * m[15] - m[4] * m[3] * m[14]
            - m[12] * m[2] * m[7] + m[12] * m[3] * m[6]
        inv[10] = m[0] * m[5] * m[15] - m[0] * m[7] * m[13] - m[4] * m[1] * m[15] + m[4] * m[3] * m[13]
            + m[12] * m[1] * m[7] - m[12] * m[3] * m[5]
        inv[14] = -m[0] * m[5] * m[14] + m[0] * m[6] * m[13] + m[4] * m[1] * m[14] - m[4] * m[2] * m[13]
            - m[12] * m[1] * m[6] + m[12] * m[2] * m[5]
        inv[3] = -m[1] * m[6] * m[11] + m[1] * m[7] * m[10] + m[5] * m[2] * m[11] - m[5] * m[3] * m[10]
            - m[9] * m[2] * m[7] + m[9] * m[3] * m[6]
        inv[7] = m[0] * m[6] * m[11] - m[0] * m[7] * m[10] - m[4] * m[2] * m[11] + m[4] * m[3] * m[10]
            + m[8] * m[2] * m[7] - m[8] * m[3] * m[6]
        inv[11] = -m[0] * m[5] * m[11] + m[0] * m[7] * m[9] + m[4] * m[1] * m[11] - m[4] * m[3] * m[9]
            - m[8] * m[1] * m[7] + m[8] * m[3] * m[5]
        inv[15] = m[0] * m[5] * m[10] - m[0] * m[6] * m[9] - m[4] * m[1] * m[10] + m[4] * m[2] * m[9]
            + m[8] * m[1] * m[6] - m[8] * m[2] * m[5]
        let det = m[0] * inv[0] + m[1] * inv[4] + m[2] * inv[8] + m[3] * inv[12]
        if det == 0 { return nil }
        for i in 0..<16 { inv[i] /= det }
        return Transform(columnMajor: inv)
    }
}
