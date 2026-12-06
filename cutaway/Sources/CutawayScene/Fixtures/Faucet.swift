// A gooseneck faucet: a stem, a half-turn spout, a nozzle and a lever (faucet.c).

public struct Faucet: Sendable, Equatable {
    public var bendHeight, bendRadius, tubeRadius, nozzleLength: Double

    public init(bendHeight: Double, bendRadius: Double, tubeRadius: Double, nozzleLength: Double) {
        self.bendHeight = bendHeight
        self.bendRadius = bendRadius
        self.tubeRadius = tubeRadius
        self.nozzleLength = nozzleLength
    }

    /// Where the water leaves the nozzle, relative to the stem at deck height.
    public var localOutlet: Vec3 { Vec3(0, bendHeight - nozzleLength, 2 * bendRadius) }

    /// The faucet's geometry relative to the stem at deck height, in the caller's colour and
    /// material.
    public func draw(into b: inout MeshBuilder) {
        let stemBottom = 0.06
        let outlet = localOutlet
        b.cappedCylinder(0, 0.038, 0, radius: 0.145, length: 0.076, vertical: true)
        b.cappedCylinder(from: Vec3(0, stemBottom, 0), to: bendHeight, radius: tubeRadius, vertical: true)

        b.withSavedTransform { b in
            b.translate(0, bendHeight, 0)
            for bend in stride(from: 0, to: 180, by: 6) {
                // Brushed steel takes its grain from the drawing frame's +Y. Turning +Y square to
                // the tube at the middle of each segment keeps the grain running around the tube
                // all the way over the bend; the vertices are turned back, so the shape is the same.
                let frameTurn = Double(bend + 3 - 90)
                b.withSavedTransform { b in
                    b.rotate(degrees: frameTurn, 1, 0, 0)
                    b.primitive(.quadStrip) { b in
                        for around in stride(from: 0, through: fullTurn, by: 10) {
                            spoutVertex(&b, bend: bend, around: around, frameTurn: frameTurn)
                            spoutVertex(&b, bend: bend + 6, around: around, frameTurn: frameTurn)
                        }
                    }
                }
            }
        }

        b.cappedCylinder(from: outlet, to: outlet.y + nozzleLength, radius: 0.071, vertical: true)
        b.cappedCylinder(0.24, 0.095, 0, radius: 0.085, length: 0.19, vertical: true)
        b.hardwareBox(0.30, 0.205, 0, width: 0.20, height: 0.035, depth: 0.05)
    }

    /// A spout vertex, given in a frame turned by `frameTurn` about +X.
    private func spoutVertex(_ b: inout MeshBuilder, bend: Int, around: Int, frameTurn: Double) {
        let radial = sinDegrees(Double(around))
        let normal = Vec3(cosDegrees(Double(around)), -sinDegrees(Double(bend)) * radial, cosDegrees(Double(bend)) * radial)
        let center = Vec3(0, bendRadius * sinDegrees(Double(bend)), bendRadius * (1 - cosDegrees(Double(bend))))
        b.normal(Self.unturnX(normal, degrees: frameTurn))
        b.vertex(Self.unturnX(center + normal * tubeRadius, degrees: frameTurn))
    }

    /// Turns a point or direction by −`degrees` about +X, undoing `rotate(degrees:, 1, 0, 0)`.
    private static func unturnX(_ v: Vec3, degrees: Double) -> Vec3 {
        let c = cosDegrees(degrees), s = sinDegrees(degrees)
        return Vec3(v.x, c * v.y + s * v.z, c * v.z - s * v.y)
    }
}
