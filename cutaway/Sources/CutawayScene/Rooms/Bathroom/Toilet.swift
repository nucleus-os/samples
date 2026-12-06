// The toilet (rooms/bathroom/toilet.c): the bowl loft with its rim ports and trapway, the skirt,
// seat, hinges, lid, tank and dual-flush button. It is modelled in its own units around its
// foot and scaled into the room (`position`).

#if canImport(Darwin)
internal import Darwin
#else
internal import Glibc
#endif

extension Bathroom {
    enum Toilet {
        /// The bowl rim, in model units above the foot.
        static let bowlRimY = 2.6

        // Main proportions and physical thicknesses.
        static let bowlWidth = 2.8
        static let bowlLength = 3.8
        static let wallThickness = 0.2
        static let scale = 0.76
        static let wallClearance = 0.11
        static let seatOverhang = 0.05
        static let seatGap = 0.02
        static let seatBandWidth = 0.3
        static let seatThickness = 0.16
        static let seatEdge = 0.054
        static let tankWidth = 2.6
        static let tankHeight = 1.98
        static let tankDepth = 1.1
        static let tankGap = 0.3
        static let tankLidThickness = 0.13
        static let tankLidOverhang = 0.045
        static let tankCornerRadius = 0.30
        static let tankLidGap = 0.014
        static let tankLidEdge = 0.046
        static let hingeInset = 0.2
        static let hingeLift = 0.05
        static let hingeWidth = 0.36
        static let hingeRadius = 0.106
        static let hingeOffsetX = 0.58
        static let lidThickness = 0.145
        static let lidEdge = 0.054
        static let seatColor = SIMD4<Float>(0.97, 0.97, 0.94, 1)

        // Derived dimensions and attachment positions.
        static var bowlAspect: Double { bowlLength / bowlWidth }
        static var innerBowlWidth: Double { bowlWidth - 2 * wallThickness }
        static var seatRadius: Double { bowlWidth / 2 + seatOverhang }
        static var seatBottom: Double { bowlRimY + seatGap }
        static var seatRear: Double { -seatRadius * bowlAspect }
        static var hingeZ: Double { seatRear + hingeInset }
        static var hingeY: Double { seatBottom + seatThickness + hingeLift }
        static var tankFront: Double { seatRear - tankGap }
        static var tankCenterZ: Double { tankFront - tankDepth / 2 }
        static var tankBottom: Double { bowlRimY - 0.28 }
        static var tankTop: Double { tankBottom + tankHeight }
        static var tankLidTop: Double { tankTop + tankLidGap + tankLidThickness }
        static var tankLidFront: Double { tankFront + tankLidOverhang }

        /// How far the open lid turns: its back face rests on the tank lid's rounded front edge.
        static let lidAngle: Double = {
            let rise = tankLidTop - tankLidEdge - hingeY
            let reach = hingeZ - (tankLidFront - tankLidEdge)
            let clearance = 0.006
            let lean = atan2(reach, rise) - asin((lidThickness + tankLidEdge + clearance) / hypot(reach, rise))
            return 90 + lean * 180 / (4 * atan(1.0))
        }()

        // MARK: Placement

        static var worldZ: Double {
            let tankLidBack = tankCenterZ - tankDepth / 2 - tankLidOverhang
            return Layout.backZ + wallClearance - scale * tankLidBack
        }

        /// What `positionToilet` multiplies onto the matrix stack: model units into the room.
        static func position(_ b: inout MeshBuilder) {
            b.translate(Layout.toiletX, Layout.floorY, worldZ)
            b.scale(scale, scale, scale)
        }

        static var positionTransform: Transform {
            .translation(Layout.toiletX, Layout.floorY, worldZ) * .scaling(scale, scale, scale)
        }

        /// The lid turned about the seat hinges, `open` of the way up to the tank (`placeToiletLid`).
        static func lidTransform(open: Double) -> Transform {
            positionTransform * .translation(0, hingeY, hingeZ)
                * .rotation(degrees: -lidAngle * open, axis: Vec3(1, 0, 0)) * .translation(0, 0, -hingeZ)
        }

        // MARK: Bowl sections

        /// The bowl's inside cross-section at a depth below the rim: an ellipse and its slopes
        /// with depth.
        struct BowlSection: Sendable {
            var radiusX, centerZ, radiusZ: Double
            var slopeX, slopeCenter, slopeZ: Double
        }

        /// Loft guide sections: width, center z and length as fractions of the rim's.
        private static let loft: [(depth: Double, shape: SIMD3<Double>)] = [
            (0.00, SIMD3(1.00, 0.00, 1.00)),
            (0.22, SIMD3(0.95, -0.04, 0.91)),
            (0.52, SIMD3(0.83, -0.11, 0.75)),
            (0.82, SIMD3(0.66, -0.22, 0.56)),
            (1.05, SIMD3(0.49, -0.29, 0.40)),
            (1.20, SIMD3(0.34, -0.31, 0.26)),
            (1.32, SIMD3(0.25, -0.32, 0.19)),
            (1.42, SIMD3(0.22, -0.33, 0.16)),
            (1.48, SIMD3(0.21, -0.34, 0.15)),
        ]

        /// The deepest section, where the trapway starts.
        static var outletDepth: Double { loft[loft.count - 1].depth }
        static var outletCenterZ: Double { loft[loft.count - 1].shape[1] }

        private static func loftSlope(_ a: Int, _ b: Int, _ component: Int) -> Double {
            (loft[b].shape[component] - loft[a].shape[component]) / (loft[b].depth - loft[a].depth)
        }

        /// Monotone Hermite tangents keep radii from overshooting their guide sections.
        private static func loftTangent(_ section: Int, _ component: Int) -> Double {
            if section == 0 || section == loft.count - 1 { return 0 }
            let before = loftSlope(section - 1, section, component)
            let after = loftSlope(section, section + 1, component)
            return before * after > 0 ? 2 * before * after / (before + after) : 0
        }

        static func section(atDepth depth: Double) -> BowlSection {
            var a = 0
            while a < loft.count - 2 && depth > loft[a + 1].depth { a += 1 }
            let b = a + 1
            let span = loft[b].depth - loft[a].depth
            let t = fmax(0, fmin(1, (depth - loft[a].depth) / span))
            let t2 = t * t, t3 = t2 * t
            let h00 = 2 * t3 - 3 * t2 + 1, h10 = t3 - 2 * t2 + t, h01 = -2 * t3 + 3 * t2, h11 = t3 - t2
            let d00 = 6 * t2 - 6 * t, d10 = 3 * t2 - 4 * t + 1, d11 = 3 * t2 - 2 * t
            var value = SIMD3<Double>.zero, slope = SIMD3<Double>.zero
            for component in 0..<3 {
                let p = loft[a].shape[component], q = loft[b].shape[component]
                let m = span * loftTangent(a, component), n = span * loftTangent(b, component)
                value[component] = h00 * p + h10 * m + h01 * q + h11 * n
                slope[component] = (d00 * (p - q) + d10 * m + d11 * n) / span
            }
            let rimX = innerBowlWidth / 2, rimZ = rimX * bowlAspect
            return BowlSection(radiusX: rimX * value[0], centerZ: value[1], radiusZ: rimZ * value[2],
                               slopeX: rimX * slope[0], slopeCenter: slope[1], slopeZ: rimZ * slope[2])
        }

        /// The loft's inward normal at `angle` degrees around a section.
        static func loftNormal(_ section: BowlSection, angle: Double) -> Vec3 {
            let c = cosDegrees(angle), s = sinDegrees(angle)
            // Cross product of the depth and angular tangents, facing into the bowl.
            let x = -section.radiusZ * c
            let z = -section.radiusX * s
            let y = -section.radiusZ * section.slopeX * c * c
                - section.radiusX * (section.slopeCenter + section.slopeZ * s) * s
            let normal = Vec3(x, y, z)
            return normal * (1 / length(normal))
        }

        static func surfacePoint(_ section: BowlSection, depth: Double, angle: Double, normal: Vec3, offset: Double) -> Vec3 {
            let point = Vec3(section.radiusX * cosDegrees(angle), bowlRimY - depth,
                             section.centerZ + section.radiusZ * sinDegrees(angle))
            return point + normal * offset
        }

        // MARK: Rim ports

        static func rimPortRadius(depth: Double, angle: Double) -> Double {
            hypot((depth - Layout.rimInletDepth) / 0.062, (angle - Layout.rimInletAngle) / 7.4)
        }

        private static func rimPortRecess(_ radius: Double) -> Double {
            1 - smoothstep((radius - 0.23) / 0.66)
        }

        static func rimPortOffset(_ radius: Double) -> Double {
            let shoulder = (radius - 0.92) / 0.20
            return 0.012 * exp(-shoulder * shoulder) - 0.073 * rimPortRecess(radius)
        }

        private static func rimPortPoint(depth: Double, angle: Double) -> Vec3 {
            let section = section(atDepth: depth)
            let normal = loftNormal(section, angle: angle)
            return surfacePoint(section, depth: depth, angle: angle, normal: normal,
                                offset: rimPortOffset(rimPortRadius(depth: depth, angle: angle)))
        }

        // MARK: Bowl

        /// The front follows the bowl. The rear has fuller corners and a deck under the tank.
        private static func skirtPoint(along: Double, angle: Double) -> Vec3 {
            let footRadius = 0.095, rimRadius = 0.11
            let rise = smoothstep((along - 0.1) / 0.8)
            let halfWidth = 1.12 + (bowlWidth / 2 - 1.12) * rise
            let front = 1.27 + (bowlLength / 2 - 1.27) * rise
            let rear = tankCenterZ - tankDepth / 2 + 0.035
            var inset = 0.0, y = 0.0
            if along < 0.1 {
                let bend = 90 * (0.1 - along) / 0.1
                inset = footRadius * (1 - cosDegrees(bend))
                y = footRadius * (1 - sinDegrees(bend))
            } else if along > 0.9 {
                let bend = 90 * (along - 0.9) / 0.1
                inset = rimRadius * (1 - cosDegrees(bend))
                y = bowlRimY - rimRadius * (1 - sinDegrees(bend))
            } else {
                y = footRadius + (bowlRimY - rimRadius - footRadius) * (along - 0.1) / 0.8
            }
            let c = cosDegrees(angle), z = sinDegrees(angle)
            let shape = z >= 0 ? 1 : pow(pow(abs(c), 4.8) + pow(-z, 4.8), 1 / 4.8)
            return Vec3((halfWidth - inset) * c / shape, y, (z >= 0 ? front - inset : -rear - inset) * z / shape)
        }

        private static func skirtVertex(_ b: inout MeshBuilder, along: Double, angle: Int) {
            let angleTangent = skirtPoint(along: along, angle: Double(angle) + 0.1)
                - skirtPoint(along: along, angle: Double(angle) - 0.1)
            let heightTangent = skirtPoint(along: fmin(1, along + 0.0001), angle: Double(angle))
                - skirtPoint(along: fmax(0, along - 0.0001), angle: Double(angle))
            let normal = cross(heightTangent, angleTangent)
            let magnitude = hypot(hypot(normal.x, normal.y), normal.z)
            b.normal(normal.x / magnitude, normal.y / magnitude, normal.z / magnitude)
            b.vertex(skirtPoint(along: along, angle: Double(angle)))
        }

        private static func drawSkirt(_ b: inout MeshBuilder) {
            let rings = 50
            for ring in 0..<rings {
                b.primitive(.quadStrip) { b in
                    for angle in stride(from: 0, through: fullTurn, by: angleStep) {
                        skirtVertex(&b, along: Double(ring) / Double(rings), angle: angle)
                        skirtVertex(&b, along: Double(ring + 1) / Double(rings), angle: angle)
                    }
                }
            }
        }

        private static func linerVertex(_ b: inout MeshBuilder, _ section: BowlSection, depth: Double, angle: Double) {
            var normal = loftNormal(section, angle: angle)
            let radius = rimPortRadius(depth: depth, angle: angle)
            let inPort = radius < 1.55
            let point = surfacePoint(section, depth: depth, angle: angle, normal: normal,
                                     offset: inPort ? rimPortOffset(radius) : 0)
            var shade = 1.0
            if inPort {
                let down = rimPortPoint(depth: depth + 0.003, angle: angle) - rimPortPoint(depth: depth - 0.003, angle: angle)
                let around = rimPortPoint(depth: depth, angle: angle + 0.22) - rimPortPoint(depth: depth, angle: angle - 0.22)
                normal = cross(down, around)
                // Light rolls into the cavity while the lip keeps the porcelain finish.
                shade *= 1 - 0.40 * rimPortRecess(radius)
            }
            // Approximates light returned by the surrounding white glaze inside the recess.
            let bounce = 0.72 * smoothstep((depth - 1.16) / 0.32)
            b.color(Double(ceramicColor.x) * shade, Double(ceramicColor.y) * shade, Double(ceramicColor.z) * shade, 1 - bounce)
            b.normal(normal)
            b.vertex(point)
        }

        /// One degree steps across the rim inlet, the usual step elsewhere: the loft and the
        /// trapway share this seam.
        private static func nextLinerAngle(_ angle: Int) -> Int {
            let fine = Double(angle) >= Layout.rimInletAngle - 12 && Double(angle) < Layout.rimInletAngle + 12
            return angle + (fine ? 1 : angleStep)
        }

        private static func linerAngles() -> [Int] {
            var angles: [Int] = []
            var angle = 0
            while angle <= fullTurn {
                angles.append(angle)
                angle = nextLinerAngle(angle)
            }
            return angles
        }

        private static func drawLoft(_ b: inout MeshBuilder, bottomDepth: Double) {
            let rimRings = 24, loftRings = 42
            let rimBand = 0.26
            let angles = linerAngles()
            var top = 0.0
            var upper = section(atDepth: top)
            for ring in 0..<(rimRings + loftRings) {
                let bottom = ring < rimRings ? rimBand * Double(ring + 1) / Double(rimRings)
                    : rimBand + (bottomDepth - rimBand) * Double(ring - rimRings + 1) / Double(loftRings)
                let lower = section(atDepth: bottom)
                b.primitive(.quadStrip) { b in
                    for angle in angles {
                        linerVertex(&b, upper, depth: top, angle: Double(angle))
                        linerVertex(&b, lower, depth: bottom, angle: Double(angle))
                    }
                }
                upper = lower
                top = bottom
            }
        }

        /// The visible trapway rolls back into the skirt with the bowl's glaze.
        private static let trapwayDepth = 0.11, trapwaySetback = 0.13

        private static func trapwayVertex(_ b: inout MeshBuilder, _ outlet: BowlSection, mouthDepth: Double, bend: Double,
                                          angle: Int) {
            let c = cosDegrees(Double(angle)), s = sinDegrees(Double(angle))
            let drop = sinDegrees(bend), radius = cosDegrees(bend)
            let dy = -trapwayDepth * radius
            let dx = -outlet.radiusX * drop * c
            let dz = -2 * trapwaySetback * drop * radius - outlet.radiusZ * drop * s
            // The radial derivative's common scale of cos(bend) cancels in the normal.
            let around = Vec3(-outlet.radiusX * s, 0, outlet.radiusZ * c)
            let normal = cross(Vec3(dx, dy, dz), around)
            let magnitude = hypot(hypot(normal.x, normal.y), normal.z)
            b.color(Double(ceramicColor.x), Double(ceramicColor.y), Double(ceramicColor.z), 0.28)
            b.normal(normal.x / magnitude, normal.y / magnitude, normal.z / magnitude)
            b.vertex(outlet.radiusX * radius * c, bowlRimY - mouthDepth - trapwayDepth * drop,
                     outlet.centerZ - trapwaySetback * drop * drop + outlet.radiusZ * radius * s)
        }

        private static func drawOutlet(_ b: inout MeshBuilder) {
            let depth = outletDepth
            let outlet = section(atDepth: depth)
            let bendSteps = 18
            let step = 90.0 / Double(bendSteps)
            let angles = linerAngles()
            for ring in 0..<bendSteps {
                b.primitive(.quadStrip) { b in
                    for angle in angles {
                        trapwayVertex(&b, outlet, mouthDepth: depth, bend: Double(ring) * step, angle: angle)
                        trapwayVertex(&b, outlet, mouthDepth: depth, bend: Double(ring + 1) * step, angle: angle)
                    }
                }
            }
            b.color(ceramicColor)
        }

        private static func drawBowl(_ b: inout MeshBuilder) {
            drawSkirt(&b)
            b.normal(0, 1, 0)
            b.primitive(.quadStrip) { b in
                for a in stride(from: 0, through: fullTurn, by: angleStep) {
                    b.vertex(innerBowlWidth / 2 * cosDegrees(Double(a)), bowlRimY,
                             innerBowlWidth / 2 * bowlAspect * sinDegrees(Double(a)))
                    b.vertex(skirtPoint(along: 1, angle: Double(a)))
                }
            }
            drawLoft(&b, bottomDepth: outletDepth)
            drawOutlet(&b)
        }

        // MARK: Seat and lid

        /// Offsetting along the ellipse's normal keeps the rolled edge an even width.
        private static func seatOutlineVertex(_ b: inout MeshBuilder, radius: Double, inset: Double, y: Double,
                                              radialNormal: Double, verticalNormal: Double, angle: Int) {
            let rz = radius * bowlAspect, c = cosDegrees(Double(angle)), s = sinDegrees(Double(angle))
            let length = hypot(c / radius, s / rz)
            let nx = c / (radius * length), nz = s / (rz * length)
            b.normal(nx * radialNormal, verticalNormal, nz * radialNormal)
            b.vertex(radius * c - inset * nx, y, rz * s - inset * nz)
        }

        private static let edgeSteps = 6

        private static func seatVertex(_ b: inout MeshBuilder, profile: Int, angle: Int) {
            let edge = profile / (edgeSteps + 1)
            let step = profile % (edgeSteps + 1)
            let inner = edge >= 2
            let top = edge == 1 || edge == 2
            let bend = 90.0 * Double(edge % 2 != 0 ? step : edgeSteps - step) / Double(edgeSteps)
            let side: Double = inner ? -1 : 1
            let inset = side * seatEdge * (1 - cosDegrees(bend))
            let y = seatEdge * (1 - sinDegrees(bend))
            seatOutlineVertex(&b, radius: seatRadius - (inner ? seatBandWidth : 0), inset: inset,
                              y: seatBottom + (top ? seatThickness - y : y), radialNormal: side * cosDegrees(bend),
                              verticalNormal: top ? sinDegrees(bend) : -sinDegrees(bend), angle: angle)
        }

        private static func drawSeat(_ b: inout MeshBuilder) {
            let profiles = 4 * (edgeSteps + 1)
            for profile in 0..<profiles {
                let next = (profile + 1) % profiles
                b.primitive(.quadStrip) { b in
                    for angle in stride(from: 0, through: fullTurn, by: angleStep) {
                        seatVertex(&b, profile: profile, angle: angle)
                        seatVertex(&b, profile: next, angle: angle)
                    }
                }
            }
        }

        private static let barrelEdgeSteps = 5
        private static let barrelLastProfile = 2 * barrelEdgeSteps + 1

        private static func barrelVertex(_ b: inout MeshBuilder, halfWidth: Double, radius: Double, profile: Int,
                                         angle: Int) {
            let fillet = radius * 0.24
            let side = profile <= barrelEdgeSteps ? -1 : 1
            let step = side < 0 ? barrelEdgeSteps - profile : profile - barrelEdgeSteps - 1
            let bend = 90.0 * Double(step) / Double(barrelEdgeSteps)
            let r = radius - fillet * (1 - cosDegrees(bend))
            let a = Double(angle)
            b.normal(Double(side) * sinDegrees(bend), cosDegrees(bend) * cosDegrees(a), cosDegrees(bend) * sinDegrees(a))
            b.vertex(Double(side) * (halfWidth - fillet * (1 - sinDegrees(bend))), r * cosDegrees(a), r * sinDegrees(a))
        }

        /// A horizontal barrel with a small roll around each end.
        private static func drawBarrel(_ b: inout MeshBuilder, width: Double, radius: Double) {
            for ring in 0..<barrelLastProfile {
                b.primitive(.quadStrip) { b in
                    for angle in stride(from: 0, through: fullTurn, by: 6) {
                        barrelVertex(&b, halfWidth: width / 2, radius: radius, profile: ring + 1, angle: angle)
                        barrelVertex(&b, halfWidth: width / 2, radius: radius, profile: ring, angle: angle)
                    }
                }
            }
            for side in [-1, 1] {
                b.primitive(.triangleFan) { b in
                    b.normal(Double(side), 0, 0)
                    b.vertex(Double(side) * width / 2, 0, 0)
                    for angle in stride(from: 0, through: fullTurn, by: 6) {
                        barrelVertex(&b, halfWidth: width / 2, radius: radius, profile: side > 0 ? barrelLastProfile : 0,
                                     angle: side * angle)
                    }
                }
            }
        }

        private static func drawSeatHinges(_ b: inout MeshBuilder) {
            let postBase = bowlRimY - 0.012
            let postTop = hingeY - hingeRadius * 0.32
            for side in [-1, 1] {
                let x = Double(side) * hingeOffsetX
                b.roundedBox(x, (postBase + postTop) / 2, hingeZ, width: 0.23, height: postTop - postBase, depth: 0.20,
                             cornerRadius: 0.08, edgeRadius: 0.036, taper: 0)
                b.withSavedTransform { b in
                    b.translate(x, hingeY, hingeZ)
                    drawBarrel(&b, width: hingeWidth, radius: hingeRadius)
                }
            }
        }

        private static let lidLastProfile = 2 * edgeSteps + 1

        private static func lidVertex(_ b: inout MeshBuilder, profile: Int, angle: Int) {
            let top = profile > edgeSteps
            let edgeStep = top ? profile - edgeSteps - 1 : edgeSteps - profile
            let bend = 90.0 * Double(edgeStep) / Double(edgeSteps)
            let inset = lidEdge * (1 - cosDegrees(bend))
            let y = lidEdge * (1 - sinDegrees(bend))
            seatOutlineVertex(&b, radius: seatRadius, inset: inset, y: top ? lidThickness - y : y,
                              radialNormal: cosDegrees(bend), verticalNormal: top ? sinDegrees(bend) : -sinDegrees(bend),
                              angle: angle)
        }

        /// The lid lying closed, its underside at hinge height.
        private static func drawLidGeometry(_ b: inout MeshBuilder) {
            for profile in 0..<lidLastProfile {
                b.primitive(.quadStrip) { b in
                    for angle in stride(from: 0, through: fullTurn, by: angleStep) {
                        lidVertex(&b, profile: profile, angle: angle)
                        lidVertex(&b, profile: profile + 1, angle: angle)
                    }
                }
            }
            for side in [-1, 1] {
                b.primitive(.triangleFan) { b in
                    b.normal(0, Double(side), 0)
                    b.vertex(0, side > 0 ? lidThickness : 0, 0)
                    for angle in stride(from: 0, through: fullTurn, by: angleStep) {
                        lidVertex(&b, profile: side > 0 ? lidLastProfile : 0, angle: -side * angle)
                    }
                }
            }
        }

        // MARK: Tank and flush button

        private static func drawTank(_ b: inout MeshBuilder) {
            b.roundedBox(0, tankBottom + tankHeight / 2, tankCenterZ, width: tankWidth, height: tankHeight, depth: tankDepth,
                         cornerRadius: tankCornerRadius, edgeRadius: 0.085, taper: 0.11)
        }

        private static func drawTankLid(_ b: inout MeshBuilder) {
            b.roundedBox(0, tankTop - 0.035, tankCenterZ, width: tankWidth - 0.16, height: 0.10 + tankLidGap,
                         depth: tankDepth - 0.16, cornerRadius: tankCornerRadius - 0.04, edgeRadius: 0.022, taper: 0)
            b.roundedBox(0, tankTop + tankLidGap + tankLidThickness / 2, tankCenterZ, width: tankWidth + 2 * tankLidOverhang,
                         height: tankLidThickness, depth: tankDepth + 2 * tankLidOverhang,
                         cornerRadius: tankCornerRadius + tankLidOverhang, edgeRadius: tankLidEdge, taper: 0)
        }

        /// One side of the dual-flush cap, with the straight edge facing the split. Its arc runs
        /// in radians through libm, as the reference's does.
        private static func flushButtonVertex(_ b: inout MeshBuilder, side: Int, index: Int, ring: Int, split: Bool) {
            let radius = 0.184, gap = 0.012, bevel = 0.012
            let bend = 30.0 * Double(ring < 0 ? 0 : ring)
            let r = radius - bevel * (1 - cosDegrees(bend))
            let chord = gap + bevel * (1 - cosDegrees(bend))
            let limit = acos(chord / r)
            let angle = limit * (2.0 * Double(index) / 24 - 1)
            let nx = split ? Double(-side) : Double(side) * cos(angle)
            let nz = split ? 0 : sin(angle)
            b.normal(nx * cosDegrees(bend), sinDegrees(bend), nz * cosDegrees(bend))
            let y = ring < 0 ? 0.008 : 0.024 + bevel * sinDegrees(bend)
            b.vertex(Double(side) * r * cos(angle), y, r * sin(angle))
        }

        private static func drawFlushButtonHalf(_ b: inout MeshBuilder, side: Int) {
            for ring in -1..<3 {
                b.primitive(.quadStrip) { b in
                    for i in 0...24 {
                        let index = side > 0 ? i : 24 - i
                        flushButtonVertex(&b, side: side, index: index, ring: ring, split: false)
                        flushButtonVertex(&b, side: side, index: index, ring: ring + 1, split: false)
                    }
                }
                b.primitive(.quads) { b in
                    let start = side > 0 ? 24 : 0
                    flushButtonVertex(&b, side: side, index: start, ring: ring, split: true)
                    flushButtonVertex(&b, side: side, index: start, ring: ring + 1, split: true)
                    flushButtonVertex(&b, side: side, index: 24 - start, ring: ring + 1, split: true)
                    flushButtonVertex(&b, side: side, index: 24 - start, ring: ring, split: true)
                }
            }
            b.primitive(.triangleFan) { b in
                b.normal(0, 1, 0)
                b.vertex(Double(side) * 0.08, 0.036, 0)
                for i in 0...24 { flushButtonVertex(&b, side: side, index: side > 0 ? 24 - i : i, ring: 3, split: false) }
                flushButtonVertex(&b, side: side, index: side > 0 ? 24 : 0, ring: 3, split: false)
            }
        }

        /// The bezel's radial cross-section: radius, height, and the normal's radial and
        /// vertical parts.
        private static let bezelSection: [SIMD4<Double>] = [
            SIMD4(0.221, -0.020, 1.0, 0.0),
            SIMD4(0.225, 0.015, 1.0, 0.0),
            SIMD4(0.220, 0.026, 0.7, 0.7),
            SIMD4(0.210, 0.031, 0.0, 1.0),
            SIMD4(0.194, 0.031, 0.0, 1.0),
            SIMD4(0.188, 0.025, -0.7, 0.7),
            SIMD4(0.188, -0.014, -1.0, 0.0),
        ]

        private static func drawFlushBezel(_ b: inout MeshBuilder) {
            for ring in 0..<(bezelSection.count - 1) {
                b.primitive(.quadStrip) { b in
                    for angle in stride(from: 0, through: fullTurn, by: 6) {
                        let c = cosDegrees(Double(angle)), z = sinDegrees(Double(angle))
                        for edge in ring...(ring + 1) {
                            let p = bezelSection[edge]
                            b.normal(p[2] * c, p[3], p[2] * z)
                            b.vertex(p[0] * c, p[1], p[0] * z)
                        }
                    }
                }
            }
        }

        private static func drawFlushButtonGeometry(_ b: inout MeshBuilder) {
            b.withSavedTransform { b in
                b.translate(-0.96, tankLidTop + 0.019, tankCenterZ)
                b.color(SIMD3<Float>(0.59, 0.61, 0.63))
                drawFlushBezel(&b)
                b.color(SIMD3<Float>(0.31, 0.33, 0.35))
                b.withSavedTransform { b in
                    b.rotate(degrees: 90, 0, 0, 1)
                    drawBarrel(&b, width: 0.02, radius: 0.187)
                }
                for side in [-1, 1] {
                    b.color(side < 0 ? SIMD3<Float>(0.78, 0.80, 0.82) : SIMD3<Float>(0.68, 0.70, 0.72))
                    drawFlushButtonHalf(&b, side: side)
                }
            }
        }

        // MARK: Scene objects

        /// Bowl, tank, seat and hinges.
        static func draw(into b: inout MeshBuilder) {
            b.withSavedTransform { b in
                position(&b)
                b.color(ceramicColor)
                b.beginSurfaceMaterial(.porcelain)
                drawBowl(&b)
                drawTank(&b)
                drawTankLid(&b)
                b.color(seatColor)
                drawSeat(&b)
                drawSeatHinges(&b)
                b.endMaterial()
            }
        }

        /// The lid in the space `lidTransform` places.
        static func drawLid(into b: inout MeshBuilder) {
            b.color(seatColor)
            b.beginSurfaceMaterial(.porcelain)
            drawLidGeometry(&b)
            b.endMaterial()
        }

        static func drawFlushButton(into b: inout MeshBuilder) {
            b.withSavedTransform { b in
                position(&b)
                b.color(metalColor)
                b.beginSurfaceMaterial(.steel)
                drawFlushButtonGeometry(&b)
                b.endMaterial()
            }
        }
    }
}
