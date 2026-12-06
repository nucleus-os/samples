// The vanity (rooms/bathroom/vanity.c): an oak cabinet with a marble countertop, a vessel basin
// with its faucet and drain, two doors that open together, and the mirror above it between two
// light bars. The vanity's parts are drawn around its placement and the mirror's around its own:
// x across, y up, z out from the wall.

#if canImport(Darwin)
internal import Darwin
#else
internal import Glibc
#endif

extension Bathroom {
    struct Vanity: Sendable {
        /// The middle of its back edge on the floor, facing +Z at yaw 0.
        var placement: Placement
        /// The middle of the mirror on the wall's face.
        var mirror: Placement

        static let oak = TextureName("resources/textures/vanity-oak.bmp")
        static let marble = TextureName("resources/textures/vanity-marble.bmp")
        static let oakRepeat = 3.2
        /// Dark grey stone, so the white basin stands out against the countertop.
        static let countertopTint = SIMD4<Float>(0.60, 0.62, 0.64, 1)

        /// A box by its middle: y up from the floor, z out from the wall.
        struct Panel: Sendable {
            var y, z, width, height, depth: Double
        }

        static let plinth = Panel(y: 0.09, z: 1.105, width: 2.98, height: 0.18, depth: 1.96)
        static let cabinet = Panel(y: 1.11, z: 1.205, width: 3.22, height: 2.05, depth: 2.26)
        static let door = Panel(y: 1.11, z: 2.365, width: 1.49, height: 1.84, depth: 0.12)
        static let countertop = Panel(y: 2.28, z: 1.205, width: 3.40, height: 0.24, depth: 2.41)
        static let doorOffsetX = 0.78

        /// The vessel basin stands on the countertop, its middle `basinZ` out from the wall.
        static let basinZ = 1.365, basinHeight = 0.58
        static let sinkWidth = 2.36, sinkLength = 1.44, sinkRim = 0.10
        static let sinkInnerDepth = 0.47
        static let sinkDrainOpening = 0.135

        // The mirror, around its middle on the wall's face.
        static let mirrorHalfWidth = 1.38
        static let mirrorHalfHeight = 1.28
        /// The glass, in front of the frame.
        static let glassOut = 0.17
        /// Each light bar's middle, from the mirror's.
        static let barOffsetX = 1.49
        /// Where each bar's light shines from.
        static let lightOut = 0.31

        static let faucet = Faucet(bendHeight: 0.79, bendRadius: 0.41, tubeRadius: 0.065, nozzleLength: 0.084)

        // MARK: Where things are

        var floorFront: Placement {
            Placement(placement.point(Vec3(0, 0, Self.door.z + Self.door.depth / 2)), yawDegrees: placement.yawDegrees)
        }

        /// What the basin and faucet stand on.
        static var countertopTop: Double { countertop.y + countertop.height / 2 }
        static var basinRimY: Double { countertopTop + basinHeight }

        /// The local reflection probe, just above the basin.
        var probeCenter: Vec3 { placement.point(Vec3(0, Self.basinRimY + 0.47, Self.basinZ + 0.28)) }

        /// The middle of the basin's rim, in world space.
        var basinRimCenter: Vec3 { placement.point(Vec3(0, Self.basinRimY, Self.basinZ)) }

        /// On the countertop behind the basin.
        var faucetPlacement: Placement {
            let base = Vec3(0, Self.countertopTop, Self.countertop.z - 0.84)
            return Placement(placement.point(base), yawDegrees: placement.yawDegrees)
        }

        /// How far the basin's inside surface is below its rim, x and z from the rim's middle.
        static func basinInsideDepth(x: Double, z: Double) -> Double {
            let u = x / (sinkWidth / 2 - sinkRim), v = z / (sinkLength / 2 - sinkRim)
            return sinkInnerDepth * fmax(0, 1 - u * u - v * v).squareRoot()
        }

        /// The basin's inside for its running water, around the middle of the rim.
        struct Basin: BasinShape {
            func surfaceY(x: Double, z: Double) -> Double { -Vanity.basinInsideDepth(x: x, z: z) }

            /// The pool narrows toward the bottom.
            func footprint(level: Double) -> WaterFootprint {
                let depth = -level / Vanity.sinkInnerDepth
                let fraction = fmax(0, 1 - depth * depth).squareRoot()
                return WaterFootprint(centerX: 0, centerZ: 0,
                                      radiusX: fraction * (Vanity.sinkWidth / 2 - Vanity.sinkRim),
                                      radiusZ: fraction * (Vanity.sinkLength / 2 - Vanity.sinkRim),
                                      squareness: 0, yawDegrees: 0)
            }
        }

        var sinkBasin: SinkBasin<Basin> {
            SinkBasin(placement: Placement(basinRimCenter, yawDegrees: placement.yawDegrees),
                      outlet: faucetPlacement.point(Self.faucet.localOutlet), shape: Basin(),
                      emptyLevel: -Self.sinkInnerDepth + 0.007, fillRise: 0.084)
        }

        // MARK: Cabinet

        private func panel(_ b: inout MeshBuilder, _ texture: TextureName, _ repeatSize: Double, x: Double, _ panel: Panel) {
            b.texturedBox(texture, repeatSize: repeatSize, x, panel.y, panel.z, width: panel.width, height: panel.height,
                          depth: panel.depth)
        }

        /// The open-front oak carcass, shelf, plumbing and marble countertop.
        func drawCabinet(into b: inout MeshBuilder) {
            b.withSavedTransform { b in
                b.apply(placement)
                b.color(SIMD3<Float>(0.76, 0.73, 0.69))
                b.beginSurfaceMaterial(.wood)
                panel(&b, Self.oak, Self.oakRepeat, x: 0, Self.plinth)
                b.color(1, 1, 1)
                let box = Self.cabinet
                let thickness = 0.105, back = box.z - box.depth / 2
                let clearWidth = box.width - 2 * thickness
                for side in [-1.0, 1.0] {
                    let end = Panel(y: box.y, z: box.z, width: thickness, height: box.height, depth: box.depth)
                    panel(&b, Self.oak, Self.oakRepeat, x: side * (box.width - thickness) / 2, end)
                    let deck = Panel(y: box.y + side * (box.height - thickness) / 2, z: box.z, width: clearWidth,
                                     height: thickness, depth: box.depth)
                    panel(&b, Self.oak, Self.oakRepeat, x: 0, deck)
                }
                let backing = Panel(y: box.y, z: back + thickness / 2, width: clearWidth, height: box.height - 2 * thickness,
                                    depth: thickness)
                let shelf = Panel(y: 0.86, z: box.z - 0.10, width: clearWidth, height: 0.085, depth: box.depth - 0.40)
                panel(&b, Self.oak, Self.oakRepeat, x: 0, backing)
                panel(&b, Self.oak, Self.oakRepeat, x: 0, shelf)

                // The tailpiece under the drain, and the trap arm back to the wall.
                b.color(metalColor)
                b.beginSurfaceMaterial(.steel)
                b.cappedCylinder(0, 1.85, Self.basinZ, radius: 0.065, length: 0.54, vertical: true)
                b.cappedCylinder(from: Vec3(0, 1.61, back + thickness), to: Self.basinZ, radius: 0.058, vertical: false)
                b.color(Self.countertopTint)
                b.beginSurfaceMaterial(.marble)
                panel(&b, Self.marble, Self.countertop.width, x: 0, Self.countertop)
                b.endMaterial()
            }
        }

        /// The door hung on `side`: the two meet in the middle, hang on their outer front edges
        /// and open together.
        func door(_ side: HingeSide, open: Double) -> CabinetDoor {
            let panel = Self.door
            let hinge = Vec3(side.sign * (Self.doorOffsetX + panel.width / 2), panel.y - panel.height / 2,
                             panel.z + panel.depth / 2)
            return CabinetDoor(
                hinge: Placement(placement.point(hinge), yawDegrees: placement.yawDegrees), hingeSide: side,
                width: panel.width, height: panel.height, thickness: panel.depth, swingDegrees: 100, open: open,
                material: .wood, texture: Self.oak, textureRepeat: Self.oakRepeat, pullInset: 0.225, pullHeight: 1.56)
        }

        func drawSoap(into b: inout MeshBuilder) {
            var soap = placement
            soap.position = placement.point(Vec3(-1.43, Self.countertopTop, 1.05))
            b.handSoap(at: soap, height: 0.60)
        }

        func drawToiletPaper(into b: inout MeshBuilder) {
            var holder = placement
            holder.position = placement.point(Vec3(Self.cabinet.width / 2, 1.75, 1.65))
            b.toiletPaper(at: holder)
        }

        // MARK: Basin, faucet and drain

        private static func sinkInteriorVertex(_ b: inout MeshBuilder, fraction: Double, angle: Int) {
            let rx = sinkWidth / 2 - sinkRim, rz = sinkLength / 2 - sinkRim
            let c = cosDegrees(Double(angle)), s = sinDegrees(Double(angle))
            let start = asin(sinkDrainOpening / hypot(rx * c, rz * s))
            let latitude = start + fraction * (1.570796326794897 - start)
            let x = sin(latitude) * c, y = -cos(latitude), z = sin(latitude) * s
            b.normal(-x / rx, -y / sinkInnerDepth, -z / rz)
            b.vertex(rx * x, sinkInnerDepth * y, rz * z)
        }

        /// The basin around the middle of its rim.
        private static func drawBasinGeometry(_ b: inout MeshBuilder) {
            let width = sinkWidth, length = sinkLength, rim = sinkRim
            b.basinHemisphere(width: width, depth: basinHeight, length: length, inward: false)
            let rings = 32
            for ring in 0..<rings {
                b.primitive(.quadStrip) { b in
                    for angle in stride(from: 0, through: fullTurn, by: angleStep) {
                        sinkInteriorVertex(&b, fraction: Double(ring + 1) / Double(rings), angle: angle)
                        sinkInteriorVertex(&b, fraction: Double(ring) / Double(rings), angle: angle)
                    }
                }
            }
            b.normal(0, 1, 0)
            b.primitive(.quadStrip) { b in
                for angle in stride(from: 0, through: fullTurn, by: angleStep) {
                    let c = cosDegrees(Double(angle)), s = sinDegrees(Double(angle))
                    b.vertex(width / 2 * c, 0, length / 2 * s)
                    b.vertex((width / 2 - rim) * c, 0, (length / 2 - rim) * s)
                }
            }
        }

        func drawBasin(into b: inout MeshBuilder) {
            b.withSavedTransform { b in
                b.apply(placement)
                b.translate(0, Self.basinRimY, Self.basinZ)
                b.color(ceramicColor)
                b.beginSurfaceMaterial(.porcelain)
                Self.drawBasinGeometry(&b)
                b.endMaterial()
            }
        }

        func drawFaucet(into b: inout MeshBuilder) {
            b.withSavedTransform { b in
                b.apply(faucetPlacement)
                b.color(metalColor)
                b.beginSurfaceMaterial(.steel)
                Self.faucet.draw(into: &b)
                b.endMaterial()
            }
        }

        /// The flange overlaps the porcelain opening, then slopes into a recessed throat; the
        /// stopper is fixed open with a gap under its cap. Drawn around the middle of the rim.
        private static func drawDrainGeometry(_ b: inout MeshBuilder) {
            let bottom = -sinkInnerDepth
            let radius: [5 of Double] = [0.159, sinkDrainOpening, 0.108, 0.098, 0.091]
            let height: [5 of Double] = [0.011, 0.015, 0.013, -0.004, -0.068]
            let shade: [5 of Double] = [1.00, 1.00, 0.79, 0.52, 0.24]
            for ring in 0..<4 {
                let run = radius[ring] - radius[ring + 1]
                let rise = height[ring] - height[ring + 1]
                b.primitive(.quadStrip) { b in
                    for angle in stride(from: fullTurn, through: 0, by: -6) {
                        let c = cosDegrees(Double(angle)), s = sinDegrees(Double(angle))
                        b.normal(-rise * c, run, -rise * s)
                        for edge in ring...(ring + 1) {
                            b.color(Double(metalColor.x) * shade[edge], Double(metalColor.y) * shade[edge],
                                    Double(metalColor.z) * shade[edge])
                            let x = radius[edge] * c, z = radius[edge] * s
                            let y = edge == 0 ? 0.003 - basinInsideDepth(x: x, z: z) : bottom + height[edge]
                            b.vertex(x, y, z)
                        }
                    }
                }
            }

            b.color(SIMD3<Float>(0.13, 0.15, 0.16))
            b.normal(0, 1, 0)
            b.primitive(.triangleFan) { b in
                b.vertex(0, bottom + height[4], 0)
                for angle in stride(from: fullTurn, through: 0, by: -6) {
                    b.vertex(radius[4] * cosDegrees(Double(angle)), bottom + height[4], radius[4] * sinDegrees(Double(angle)))
                }
            }

            b.color(metalColor)
            b.cappedCylinder(0, bottom - 0.005, 0, radius: 0.026, length: 0.110, vertical: true)
            b.withSavedTransform { b in
                b.translate(0, bottom + 0.060, 0)
                b.scale(0.116, 0.024, 0.116)
                b.sphere(radius: 1, slices: 48, stacks: 20)
            }
        }

        func drawDrain(into b: inout MeshBuilder) {
            b.withSavedTransform { b in
                b.apply(placement)
                b.translate(0, Self.basinRimY, Self.basinZ)
                b.color(metalColor)
                b.beginSurfaceMaterial(.steel)
                Self.drawDrainGeometry(&b)
                b.endMaterial()
            }
        }

        // MARK: Mirror

        func drawMirrorFrame(into b: inout MeshBuilder) {
            b.withSavedTransform { b in
                b.apply(mirror)
                b.beginSurfaceMaterial(.matte)
                b.color(SIMD3<Float>(0.19, 0.21, 0.23))
                b.box(0, 0, 0.08, width: 3.24, height: 2.70, depth: 0.16)
                b.endMaterial()
            }
        }

        var mirrorGeometry: Mirror {
            let glass = MountFrame(parent: mirror, origin: Vec3(0, 0, Self.glassOut), along: Vec3(1, 0, 0),
                                   outward: Vec3(0, 0, 1))
            let w = Self.mirrorHalfWidth, h = Self.mirrorHalfHeight
            return Mirror(corners: [glass.point(Vec3(-w, -h, 0)), glass.point(Vec3(w, -h, 0)), glass.point(Vec3(w, h, 0)),
                                    glass.point(Vec3(-w, h, 0))],
                          normal: glass.outward)
        }

        /// The same world-space aperture for the visible glass, picking and the mirror stencil.
        func drawMirrorGlass(into b: inout MeshBuilder) {
            let glass = mirrorGeometry
            b.primitive(.quads) { b in
                b.normal(glass.normal)
                for i in 0..<4 { b.vertex(glass.corners[i]) }
            }
        }

        /// Upright beside the glass, on the glass's mounting face.
        func barMount(_ side: HingeSide) -> MountFrame {
            MountFrame(parent: mirror, origin: Vec3(side.sign * Self.barOffsetX, 0, Self.glassOut), along: Vec3(0, 1, 0),
                       outward: Vec3(0, 0, 1))
        }

        /// Where a light bar's light shines from.
        func lightPosition(_ side: HingeSide) -> Vec3 {
            barMount(side).point(Vec3(0, 0, Self.lightOut - Self.glassOut))
        }

        func drawLightBars(into b: inout MeshBuilder, lit: Bool) {
            let emission = SIMD4<Float>(5.9, 5.8, 5.5, 1)
            for side in [HingeSide.left, .right] {
                b.lightBar(barMount(side), length: 2.48, emission: emission, lit: lit)
            }
        }
    }
}
