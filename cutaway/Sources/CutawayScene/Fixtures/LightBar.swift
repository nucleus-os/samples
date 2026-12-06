// The glowing bar (light_bar.c). The room owns any light that illuminates nearby surfaces.

extension MeshBuilder {
    /// A bar `length` long centered on `frame`, along its X and facing its +Z, glowing with
    /// `emission` when `lit`.
    public mutating func lightBar(_ frame: MountFrame, length: Double, emission: SIMD4<Float>, lit: Bool) {
        // About 4 cm wide and 2 cm deep, with rounded sides.
        let barWidth = 0.135, barDepth = 0.065
        let cornerRadius = 0.066, edgeRadius = 0.024
        withSavedTransform { b in
            b.apply(frame)
            // Rounded boxes round their XZ cross-section: put the box's length on frame X.
            b.rotate(degrees: -90, 0, 0, 1)
            b.beginSurfaceMaterial(.emissive)
            b.color(0.88, 0.90, 0.91)
            b.material(.emission(lit ? emission : lampAmbient))
            b.roundedBox(0, 0, 0, width: barWidth, height: length, depth: barDepth, cornerRadius: cornerRadius,
                         edgeRadius: edgeRadius, taper: 0)
            b.material(.emission(lampAmbient))
            b.endMaterial()
        }
    }
}
