// A pump bottle of hand soap (hand_soap.c).

extension MeshBuilder {
    /// A soap bottle `height` tall standing at `placement`.
    public mutating func handSoap(at placement: Placement, height: Double) {
        beginSurfaceMaterial(.matte)
        color(0.22, 0.53, 0.47)
        withSavedTransform { b in
            b.apply(placement)
            let sizeScale = height / 0.60
            b.roundedBox(0, 0.215 * sizeScale, 0, width: 0.28 * sizeScale, height: 0.43 * sizeScale,
                         depth: 0.23 * sizeScale, cornerRadius: 0.052 * sizeScale, edgeRadius: 0.025 * (height / 0.60),
                         taper: 0)
            // Collar.
            b.cappedCylinder(0, 0.445 * sizeScale, 0, radius: 0.082 * sizeScale, length: 0.055 * sizeScale, vertical: true)
            // Stem.
            b.cappedCylinder(0, 0.510 * sizeScale, 0, radius: 0.029 * sizeScale, length: 0.105 * sizeScale, vertical: true)
            // Pump head.
            b.roundedBox(0, 0.5775 * sizeScale, 0.060 * sizeScale, width: 0.12 * sizeScale, height: 0.045 * sizeScale,
                         depth: 0.20 * sizeScale, cornerRadius: 0.026 * sizeScale, edgeRadius: 0.010 * sizeScale, taper: 0)
            b.endMaterial()
        }
    }
}
