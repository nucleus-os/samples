// What every fixture shares (common.h): the fixture colours, and GL's attribute save around a
// layer that changes the current colour and normal.

/// Porcelain's base colour.
public let ceramicColor = SIMD4<Float>(0.95, 0.95, 0.93, 1)
/// Brushed steel's base colour.
public let metalColor = SIMD4<Float>(0.60, 0.62, 0.64, 1)
/// No emission: what a lamp's emission returns to once it has drawn.
public let lampAmbient = SIMD4<Float>(0, 0, 0, 1)

extension MeshBuilder {
    /// Runs `body` with the current normal, colour and texture coordinate saved and restored
    /// around it (`glPushAttrib(GL_CURRENT_BIT)` … `glPopAttrib`). Records nothing: only the
    /// attributes the next primitive starts with are drawn.
    public mutating func withSavedAttributes<Result: ~Copyable, Failure: Error>(
        _ body: (inout MeshBuilder) throws(Failure) -> Result
    ) throws(Failure) -> Result {
        let saved = attributes
        defer {
            // Float → Double → Float is exact, so this restores the saved values bit for bit.
            normal(Double(saved.normal.x), Double(saved.normal.y), Double(saved.normal.z))
            color(saved.color)
            texCoord(Double(saved.texCoord.x), Double(saved.texCoord.y))
        }
        return try body(&self)
    }
}
