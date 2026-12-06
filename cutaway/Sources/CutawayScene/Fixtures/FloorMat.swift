// A bath mat (floor_mat.c).

extension MeshBuilder {
    /// A mat `width` × `depth` whose bottom center is at `placement`.
    public mutating func floorMat(at placement: Placement, width: Double, depth: Double) {
        let thickness = 0.06
        withSavedTransform { b in
            b.apply(placement)
            b.beginSurfaceMaterial(.matte)
            b.color(0.28, 0.34, 0.37)
            b.roundedBox(0, thickness / 2, 0, width: width, height: thickness, depth: depth, cornerRadius: 0.12,
                         edgeRadius: 0.02, taper: 0)
            b.endMaterial()
        }
    }
}
