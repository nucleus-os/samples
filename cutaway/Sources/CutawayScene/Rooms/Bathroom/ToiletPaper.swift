// A toilet paper holder with its roll (rooms/bathroom/toilet_paper.c).

extension MeshBuilder {
    /// The holder's wall plate, two arms and spindle, and the roll on it, at `placement` with
    /// local +X out of the wall.
    mutating func toiletPaper(at placement: Placement) {
        color(metalColor)
        beginSurfaceMaterial(.steel)
        withSavedTransform { b in
            b.apply(placement)
            b.hardwareBox(0.025, 0, 0, width: 0.05, height: 0.18, depth: 0.74)
            b.hardwareBox(0.175, 0, 0.31, width: 0.29, height: 0.075, depth: 0.075)
            b.hardwareBox(0.175, 0, -0.31, width: 0.29, height: 0.075, depth: 0.075)
            b.cappedCylinder(0.32, 0, 0, radius: 0.045, length: 0.62, vertical: false)
            b.endMaterial()

            b.beginSurfaceMaterial(.matte)
            b.color(0.94, 0.92, 0.87)
            b.cappedCylinder(0.32, 0, 0, radius: 0.21, length: 0.44, vertical: false)
            b.endMaterial()
        }
    }
}
