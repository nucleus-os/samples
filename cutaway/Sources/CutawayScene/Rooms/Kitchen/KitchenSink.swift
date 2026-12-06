// The kitchen's cabinets, island and L-shaped counter with a working sink (kitchen_sink.c).
// Everything is drawn around the sink unit's placement, the center of its back edge on the
// floor: x across it, z out from the wall, y up from the floor. The wall and front edges of the
// counter run are world coordinates.

/// The sink unit and the cabinet runs around it.
struct KitchenSink: Sendable {
    // A standard base cabinet, about 0.96 m wide with a 0.9 m high counter.
    static let cabinetWidth = 3.2, cabinetHeight = 2.76, cabinetDepth = 2.0
    static let countertopThickness = 0.24, countertopOverhang = 0.09
    static let countertopTop = cabinetHeight + countertopThickness
    static let wallCabinetBottom = countertopTop + 2.10
    /// The basin: a rounded square (see `WaterFootprint`), its center out from the wall.
    static let basinHalfWidth = 0.72, basinDepth = 0.70, basinZ = 1.10
    static let basinSquareness = 8.0
    static let flangeWidth = 0.10, flangeLift = 0.015
    static let drainRadius = 0.13, drainDepth = 0.05
    /// A gooseneck taller than the bathroom's, reaching over the middle of the basin.
    static let faucet = Faucet(bendHeight: 1.15, bendRadius: 0.43, tubeRadius: 0.07, nozzleLength: 0.09)
    static let faucetZ = basinZ - 2 * 0.43

    static let oak = TextureName("resources/textures/vanity-oak.bmp")
    static let marble = TextureName("resources/textures/vanity-marble.bmp")

    /// The sink unit's placement.
    let unit: Placement
    /// The open-topped cabinet under the sink; its doors are scene objects of their own.
    let cabinet: Cabinet
    let leftRun: [2 of Cabinet]
    let rightRun: Cabinet
    /// Doorless: the return run covers its front.
    let corner: Cabinet
    let returnRun: [3 of Cabinet]
    let island: Cabinet
    let leftUppers: [2 of Cabinet]
    let rightUpper: Cabinet
    let returnUppers: [3 of Cabinet]
    /// The counter's extent relative to the unit: its left and right walls along x, and the
    /// return's front end along z.
    let counterLeft, counterRight, returnEnd: Double
    /// The sink cabinet's doors, which open together.
    var doors = Hinge()

    init(placement: Placement, leftWall: Double, rightWall: Double, frontEdge: Double, windowWidth: Double,
         island islandPlacement: Placement) {
        let unit = placement
        let baseStyle = Self.baseCabinet(unit, width: Self.cabinetWidth, depth: Self.cabinetDepth)
        var cabinet = baseStyle
        cabinet.openTop = true
        let counterLeft = leftWall - unit.position.x
        let counterRight = rightWall - unit.position.x
        let returnEnd = frontEdge - unit.position.z

        let halfSink = Self.cabinetWidth / 2
        let cornerStart = counterRight - Self.cabinetDepth
        self.unit = unit
        self.cabinet = cabinet
        self.counterLeft = counterLeft
        self.counterRight = counterRight
        self.returnEnd = returnEnd
        leftRun = Self.run(baseStyle, from: Placement(unit.point(Vec3(counterLeft, 0, 0))),
                           length: -halfSink - counterLeft)
        rightRun = Self.single(baseStyle, from: Placement(unit.point(Vec3(halfSink, 0, 0))),
                               length: cornerStart - halfSink)
        corner = Self.single(baseStyle, from: Placement(unit.point(Vec3(cornerStart, 0, 0))),
                             length: Self.cabinetDepth)
        // At yaw −90 the local width runs forward along the right wall.
        returnRun = Self.run(
            baseStyle,
            from: Placement(Vec3(rightWall, unit.position.y, unit.position.z + Self.cabinetDepth), yawDegrees: -90),
            length: returnEnd - Self.cabinetDepth - Self.countertopOverhang)
        island = Self.baseCabinet(islandPlacement, width: 3.9, depth: 2.25)

        // The wall cabinets.
        let wallCabinet = Cabinet(height: 2.42, depth: 1.22, texture: Self.oak, textureRepeat: Self.cabinetWidth)
        let bottom = Self.wallCabinetBottom
        let windowClearance = windowWidth / 2 + 0.95
        let left = counterLeft + 0.40, right = counterRight - wallCabinet.depth - 0.15
        let returnStart = wallCabinet.depth + 0.15
        leftUppers = Self.run(wallCabinet, from: Placement(unit.point(Vec3(left, bottom, 0))),
                              length: -windowClearance - left)
        rightUpper = Self.single(wallCabinet, from: Placement(unit.point(Vec3(windowClearance, bottom, 0))),
                                 length: right - windowClearance)
        returnUppers = Self.run(
            wallCabinet,
            from: Placement(Vec3(rightWall, unit.position.y + bottom, unit.position.z + returnStart), yawDegrees: -90),
            length: returnEnd - returnStart - 0.55)
    }

    private static func baseCabinet(_ placement: Placement, width: Double, depth: Double) -> Cabinet {
        Cabinet(placement: placement, width: width, height: cabinetHeight, depth: depth, plinthHeight: 0.30,
                texture: oak, textureRepeat: cabinetWidth)
    }

    /// `count` cabinets of `style` side by side, filling `length` along `start`'s x.
    private static func run<let count: Int>(_ style: Cabinet, from start: Placement,
                                            length: Double) -> [count of Cabinet] {
        var style = style
        style.width = length / Double(count)
        return InlineArray { i in
            var cabinet = style
            cabinet.placement = start
            cabinet.placement.position = start.point(Vec3((Double(i) + 0.5) * style.width, 0, 0))
            return cabinet
        }
    }

    private static func single(_ style: Cabinet, from start: Placement, length: Double) -> Cabinet {
        let one: [1 of Cabinet] = run(style, from: start, length: length)
        return one[0]
    }

    // MARK: Where things are

    /// The counter's top, in world space.
    var countertopY: Double { unit.position.y + Self.countertopTop }
    /// The wall cabinets' bottom, in world space.
    var wallCabinetBottomY: Double { unit.position.y + Self.wallCabinetBottom }

    /// The floor in front of the counter, facing the way the unit does.
    var floorFront: Placement {
        var front = unit
        front.position = unit.point(Vec3(0, 0, Self.cabinetDepth + Self.countertopOverhang))
        return front
    }

    /// Where the local reflection probe sees the basin from.
    var probeCenter: Vec3 { unit.point(Vec3(0, Self.countertopTop + 0.6, Self.basinZ)) }

    private var faucetPlacement: Placement {
        Placement(unit.point(Vec3(0, Self.countertopTop, Self.faucetZ)), yawDegrees: unit.yawDegrees)
    }

    /// The basin and faucet in world space, for the running water: placed at the basin floor's
    /// center.
    var basin: SinkBasin<KitchenBasinShape> {
        SinkBasin(
            placement: Placement(unit.point(Vec3(0, Self.countertopTop - Self.basinDepth, Self.basinZ)),
                                 yawDegrees: unit.yawDegrees),
            outlet: faucetPlacement.point(Self.faucet.localOutlet),
            shape: KitchenBasinShape(),
            emptyLevel: 0.007,
            fillRise: 0.084)
    }

    /// A sink cabinet door, open as far as the doors are now.
    func door(_ side: HingeSide) -> CabinetDoor { cabinet.door(side, open: doors.open) }

    // MARK: Drawing

    /// A cabinet with its doors shut.
    private func drawClosed(_ base: Cabinet, into b: inout MeshBuilder) {
        base.draw(into: &b)
        for side in [HingeSide.left, .right] {
            let door = base.door(side, open: 0)
            b.withSavedTransform { b in
                b.multiply(door.transform)
                door.draw(into: &b)
            }
        }
    }

    func drawWallCabinets(into b: inout MeshBuilder) {
        for i in leftUppers.indices { drawClosed(leftUppers[i], into: &b) }
        drawClosed(rightUpper, into: &b)
        for i in returnUppers.indices { drawClosed(returnUppers[i], into: &b) }
    }

    /// The base cabinet runs, the island and its marble top.
    func drawStorage(into b: inout MeshBuilder) {
        for i in leftRun.indices { drawClosed(leftRun[i], into: &b) }
        drawClosed(rightRun, into: &b)
        corner.draw(into: &b)
        for i in returnRun.indices { drawClosed(returnRun[i], into: &b) }
        drawClosed(island, into: &b)

        let overhang = Self.countertopOverhang
        b.withSavedTransform { b in
            b.apply(island.placement)
            b.color(1, 1, 1)
            b.beginSurfaceMaterial(.marble)
            let halfWidth = island.width / 2 + overhang
            b.texturedBox(Self.marble, repeatSize: Self.cabinetWidth + 2 * overhang,
                          from: Vec3(-halfWidth, Self.cabinetHeight, -overhang),
                          to: Vec3(halfWidth, Self.countertopTop, island.depth + overhang))
            b.endMaterial()
        }
    }

    func drawSinkCabinet(into b: inout MeshBuilder) { cabinet.draw(into: &b) }

    /// One L-shaped slab with a square opening under the basin flange.
    func drawCountertop(into b: inout MeshBuilder) {
        let front = Self.cabinetDepth + Self.countertopOverhang
        let top = Self.countertopTop, bottom = Self.cabinetHeight
        let hole = Self.basinHalfWidth + Self.flangeWidth / 2
        let basinZ = Self.basinZ
        let up = Vec3(0, 1, 0), down = Vec3(0, -1, 0)
        let returnLeft = counterRight - front
        // Top and underside around the basin, plus the right-wall return: x0, x1, z0, z1.
        let pieces: [5 of SIMD4<Double>] = [
            SIMD4(counterLeft, counterRight, 0, basinZ - hole),
            SIMD4(counterLeft, counterRight, basinZ + hole, front),
            SIMD4(counterLeft, -hole, basinZ - hole, basinZ + hole),
            SIMD4(hole, counterRight, basinZ - hole, basinZ + hole),
            SIMD4(returnLeft, counterRight, front, returnEnd),
        ]
        let perimeter: [7 of SIMD2<Double>] = [
            SIMD2(counterLeft, 0), SIMD2(counterRight, 0), SIMD2(counterRight, returnEnd),
            SIMD2(returnLeft, returnEnd), SIMD2(returnLeft, front), SIMD2(counterLeft, front),
            SIMD2(counterLeft, 0),
        ]

        b.withSavedTransform { b in
            b.apply(unit)
            b.color(1, 1, 1)
            b.beginSurfaceMaterial(.marble)
            b.enable(.texture2D)
            b.bindTexture(Self.marble)
            b.primitive(.quads) { b in
                for i in pieces.indices {
                    let x0 = pieces[i][0], x1 = pieces[i][1], z0 = pieces[i][2], z1 = pieces[i][3]
                    let above: [4 of Vec3] = [
                        Vec3(x0, top, z1), Vec3(x1, top, z1), Vec3(x1, top, z0), Vec3(x0, top, z0),
                    ]
                    let under: [4 of Vec3] = [
                        Vec3(x0, bottom, z0), Vec3(x1, bottom, z0), Vec3(x1, bottom, z1), Vec3(x0, bottom, z1),
                    ]
                    Self.countertopQuad(&b, above, u: 0, v: 2, normal: up)
                    Self.countertopQuad(&b, under, u: 0, v: 2, normal: down)
                }
                for i in 1..<perimeter.count {
                    let x0 = perimeter[i - 1].x, z0 = perimeter[i - 1].y
                    let x1 = perimeter[i].x, z1 = perimeter[i].y
                    let alongX = z0 == z1
                    let normal = Vec3(alongX ? 0 : Double(signOf: z1 - z0, magnitudeOf: 1), 0,
                                      alongX ? Double(signOf: x0 - x1, magnitudeOf: 1) : 0)
                    let edge: [4 of Vec3] = [
                        Vec3(x1, bottom, z1), Vec3(x0, bottom, z0), Vec3(x0, top, z0), Vec3(x1, top, z1),
                    ]
                    Self.countertopQuad(&b, edge, u: alongX ? 0 : 2, v: 1, normal: normal)
                }
            }
            b.disable(.texture2D)
            b.endMaterial()
        }
    }

    /// One textured quad of the countertop, its texture fixed to the unit so the pieces around
    /// the basin opening line up. `u` and `v` pick which coordinates the texture runs along.
    private static func countertopQuad(_ b: inout MeshBuilder, _ corners: [4 of Vec3], u: Int, v: Int, normal: Vec3) {
        let repeatSize = cabinetWidth + 2 * countertopOverhang
        b.normal(normal)
        for i in corners.indices {
            b.texCoord(corners[i][u] / repeatSize, corners[i][v] / repeatSize)
            b.vertex(corners[i])
        }
    }

    /// A point on the basin's outline at `angle`, grown outward by `grow`, at height `y`; with
    /// its outward normal times `normalSign` unless that is zero.
    private static func basinPoint(_ b: inout MeshBuilder, angle: Int, grow: Double, squareness: Double, y: Double,
                                   normalSign: Double) {
        let (point, outward) = WaterFootprint.outline(squareness: squareness, angle: angle)
        let radius = basinHalfWidth + grow
        if normalSign != 0 { b.normal(normalSign * outward.x, 0, normalSign * outward.y) }
        b.vertex(radius * point.x, y, radius * point.y)
    }

    /// The flange on the countertop, the walls, the floor around the drain, and the drain.
    func drawBasin(into b: inout MeshBuilder) {
        let rim = Self.flangeLift, floor = -Self.basinDepth
        let flange = Self.flangeWidth, squareness = Self.basinSquareness
        let drain = Self.drainRadius
        b.withSavedTransform { b in
            b.apply(unit)
            b.translate(0, Self.countertopTop, Self.basinZ)
            b.color(metalColor)
            b.beginSurfaceMaterial(.steel)

            // The flange's top, from the basin's rounded corners out to almost square ones.
            b.normal(0, 1, 0)
            b.primitive(.quadStrip) { b in
                for angle in stride(from: 0, through: fullTurn, by: angleStep) {
                    Self.basinPoint(&b, angle: angle, grow: flange, squareness: 40, y: rim, normalSign: 0)
                    Self.basinPoint(&b, angle: angle, grow: 0, squareness: squareness, y: rim, normalSign: 0)
                }
            }
            // Its outer edge, down to the countertop.
            b.primitive(.quadStrip) { b in
                for angle in stride(from: 0, through: fullTurn, by: angleStep) {
                    Self.basinPoint(&b, angle: angle, grow: flange, squareness: 40, y: 0, normalSign: 1)
                    Self.basinPoint(&b, angle: angle, grow: flange, squareness: 40, y: rim, normalSign: 1)
                }
            }
            // The walls face inward.
            b.primitive(.quadStrip) { b in
                for angle in stride(from: 0, through: fullTurn, by: angleStep) {
                    Self.basinPoint(&b, angle: angle, grow: 0, squareness: squareness, y: rim, normalSign: -1)
                    Self.basinPoint(&b, angle: angle, grow: 0, squareness: squareness, y: floor, normalSign: -1)
                }
            }
            // The floor, from the walls in to the drain.
            b.normal(0, 1, 0)
            b.primitive(.quadStrip) { b in
                for angle in stride(from: 0, through: fullTurn, by: angleStep) {
                    Self.basinPoint(&b, angle: angle, grow: 0, squareness: squareness, y: floor, normalSign: 0)
                    b.vertex(drain * cosDegrees(Double(angle)), floor, drain * sinDegrees(Double(angle)))
                }
            }

            // The drain: a dark throat with a strainer cap in it.
            b.color(SIMD3<Float>(0.13, 0.15, 0.16))
            b.primitive(.quadStrip) { b in
                for angle in stride(from: 0, through: fullTurn, by: angleStep) {
                    let c = cosDegrees(Double(angle)), s = sinDegrees(Double(angle))
                    b.normal(-c, 0, -s)
                    b.vertex(drain * c, floor, drain * s)
                    b.vertex(drain * c, floor - Self.drainDepth, drain * s)
                }
            }
            b.normal(0, 1, 0)
            b.primitive(.triangleFan) { b in
                b.vertex(0, floor - Self.drainDepth, 0)
                for angle in stride(from: fullTurn, through: 0, by: -angleStep) {
                    b.vertex(drain * cosDegrees(Double(angle)), floor - Self.drainDepth,
                             drain * sinDegrees(Double(angle)))
                }
            }
            b.color(metalColor)
            b.cappedCylinder(0, floor - 0.012, 0, radius: 0.085, length: 0.02, vertical: true)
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
}

/// The kitchen basin's inside, relative to its floor's center: straight walls, so the pool has
/// the same outline at every level.
struct KitchenBasinShape: BasinShape {
    func footprint(level: Double) -> WaterFootprint {
        WaterFootprint(centerX: 0, centerZ: 0, radiusX: KitchenSink.basinHalfWidth, radiusZ: KitchenSink.basinHalfWidth,
                       squareness: KitchenSink.basinSquareness, yawDegrees: 0)
    }

    /// The stream lands on the basin floor, or on the counter outside the basin.
    func surfaceY(x: Double, z: Double) -> Double {
        footprint(level: 0).radius(x: x, z: z) < 1 ? 0 : KitchenSink.basinDepth
    }
}
