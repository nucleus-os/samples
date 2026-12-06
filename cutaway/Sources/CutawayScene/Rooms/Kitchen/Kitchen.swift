// The kitchen (rooms/kitchen/kitchen.c): an L-shaped counter run under a back-wall window, an
// island, wall cabinets and a tiled backsplash. The faucet runs into a steel basin (click it or
// press G), the sink cabinet's doors swing open together, and the window switches between day
// and night.

public struct Kitchen: Room {
    public static let id = "kitchen"
    public static let name = "Kitchen"

    /// The scene objects, in the reference's draw order.
    public enum Object: SceneObject {
        case shell
        case window
        case wallCabinets
        case tileBacksplash
        case storageAndIsland
        case sinkMat
        case sinkCabinet
        case countertop
        /// Steel reflects strongly, so the basin is in the probes: without it they would see
        /// through the countertop's opening into the cabinet.
        case sinkBasin
        case faucet
        case leftSinkDoor
        case rightSinkDoor

        public var name: String {
            switch self {
            case .shell: "shell"
            case .window: "window"
            case .wallCabinets: "wall cabinets"
            case .tileBacksplash: "tile backsplash"
            case .storageAndIsland: "storage and island"
            case .sinkMat: "sink mat"
            case .sinkCabinet: "sink cabinet"
            case .countertop: "countertop"
            case .sinkBasin: "sink basin"
            case .faucet: "faucet"
            case .leftSinkDoor: "left sink door"
            case .rightSinkDoor: "right sink door"
            }
        }

        public var flags: ObjectFlags {
            switch self {
            case .window: .dynamicMaterial
            case .faucet: .notInLocalProbe
            default: []
            }
        }

        public var pick: Target? {
            switch self {
            case .window: .window
            case .faucet: .faucet
            case .leftSinkDoor, .rightSinkDoor: .sinkDoors
            default: nil
            }
        }

        public var isMovable: Bool { self == .leftSinkDoor || self == .rightSinkDoor }
    }

    /// What a click reports for each clickable part.
    public enum Target: Int32, PickTarget {
        case nothing, faucet, sinkDoors, window

        public var name: String {
            switch self {
            case .nothing: "nothing"
            case .faucet: "faucet"
            case .sinkDoors: "sink cabinet doors"
            case .window: "day/night window"
            }
        }
    }

    /// The lights by index.
    enum LightIndex: Int {
        case overhead, window
    }

    // MARK: Layout

    /// The room's inside: 4 by 3 floor tiles and as tall as the bathroom, with the floor at y = 0.
    static let height = 8.6
    static let backZ = -1.5 * floorTileSize
    static let window = WindowFixture(placement: Placement(Vec3(0, 5.65, backZ)), width: 3.10, height: 2.28)
    static let windowOpening = WallOpening(along: window.placement.position.x, y: window.placement.position.y,
                                           width: window.width, height: window.height)
    static let layout: RoomLayout = {
        let walls = RoomFinish(material: .matte, tint: SIMD3(0.97, 0.97, 0.96))
        return RoomLayout(
            min: Vec3(-2 * floorTileSize, 0, backZ),
            max: Vec3(2 * floorTileSize, height, 1.5 * floorTileSize),
            slabThickness: 0.35, wallThickness: 0.25,
            floor: RoomFinish(material: .matte, tint: SIMD3(0.95, 0.97, 1.0),
                              texture: "resources/textures/tiles-floor.bmp", repeatU: 4 * floorTileSize,
                              repeatV: 4 * floorTileSize, tiled: true, floorTilesPerImage: 4),
            backWall: RoomWall(finish: walls, openings: [windowOpening]),
            rightWall: RoomWall(finish: walls))
    }()

    static let backsplashDepth = 0.052

    // MARK: Scene

    public let home = CameraHome(azimuth: 35, elevation: 35, zoom: 1, center: Vec3(0, 3.1, 0))
    public private(set) var lights: [Light]
    public private(set) var environment: SceneEnvironment
    public private(set) var backdrop: Backdrop

    private var sink: KitchenSink
    /// The faucet's running water.
    private var water: SinkWater<KitchenBasinShape>
    private var daylight = false
    private var faucetKeyHeld = false

    /// At night, as the reference starts.
    public init() {
        let layout = Self.layout
        let windowCenter = Self.window.placement.position
        sink = KitchenSink(placement: Placement(Vec3(windowCenter.x, layout.min.y, windowCenter.z)),
                           leftWall: layout.min.x, rightWall: layout.max.x, frontEdge: layout.max.z,
                           windowWidth: Self.window.width, island: Placement(Vec3(0.55, layout.min.y, 0.75)))
        water = SinkWater(basin: sink.basin)

        var overhead = Light()
        overhead.position = SIMD3(1.4, Float(Self.height - 0.86), 0.61)
        overhead.diffuse = SIMD3(1.16, 1.14, 1.10)
        overhead.specular = SIMD3(0.67, 0.66, 0.64)
        overhead.linear = 0.029
        overhead.radius = 0.50
        overhead.shadowSearch = 0.42
        overhead.stretch = 1
        lights = [overhead, Self.window.light(daylight: false)]

        var environment = SceneEnvironment()
        environment.roomProbeCenter = SIMD3(0, 3.87, 0.44)
        environment.localProbeCenter = SIMD3<Float>(sink.probeCenter)
        environment.openSideLight = SIMD3(0.22, 0.225, 0.23)
        layout.setBounds(of: &environment)
        self.environment = environment
        backdrop = WindowFixture.backdrop(daylight: false)
        setDaylight(false)
    }

    public func draw(_ object: Object, into b: inout MeshBuilder) {
        switch object {
        case .shell: Self.layout.draw(into: &b)
        case .window: Self.window.draw(into: &b, daylight: daylight)
        case .wallCabinets: sink.drawWallCabinets(into: &b)
        case .tileBacksplash: drawBacksplash(into: &b)
        case .storageAndIsland: sink.drawStorage(into: &b)
        case .sinkMat: drawSinkMat(into: &b)
        case .sinkCabinet: sink.drawSinkCabinet(into: &b)
        case .countertop: sink.drawCountertop(into: &b)
        case .sinkBasin: sink.drawBasin(into: &b)
        case .faucet: sink.drawFaucet(into: &b)
        case .leftSinkDoor: sink.door(.left).draw(into: &b)
        case .rightSinkDoor: sink.door(.right).draw(into: &b)
        }
    }

    public func placement(of object: Object) -> Transform {
        switch object {
        case .leftSinkDoor: sink.door(.left).transform
        case .rightSinkDoor: sink.door(.right).transform
        default: .identity
        }
    }

    private func drawSinkMat(into b: inout MeshBuilder) {
        let depth = 1.25
        var front = sink.floorFront
        front.position = front.point(Vec3(0, 0, 0.18 + depth / 2))
        b.floorMat(at: front, width: 3.2, depth: depth)
    }

    /// The backsplash between the counter and the wall cabinets: along the back wall around the
    /// window, and along the right wall.
    private func drawBacksplash(into b: inout MeshBuilder) {
        let layout = Self.layout, opening = Self.windowOpening
        let width = layout.max.x - layout.min.x
        let depth = layout.max.z - layout.min.z
        let bottom = sink.countertopY, top = sink.wallCabinetBottomY
        let windowLeft = opening.along - opening.width / 2 - layout.min.x
        let windowRight = windowLeft + opening.width
        let sill = opening.y - opening.height / 2

        b.withSavedTransform { b in
            b.translate(layout.min.x, 0, layout.min.z)
            drawBacksplashStrip(&b, left: 0, right: windowLeft, bottom: bottom, top: top)
            drawBacksplashStrip(&b, left: windowLeft, right: windowRight, bottom: bottom, top: sill)
            drawBacksplashStrip(&b, left: windowRight, right: width, bottom: bottom, top: top)
        }
        b.withSavedTransform { b in
            b.translate(layout.max.x, 0, layout.min.z)
            b.rotate(degrees: -90, 0, 1, 0)
            drawBacksplashStrip(&b, left: Self.backsplashDepth, right: depth, bottom: bottom, top: top)
        }
    }

    /// One section of backsplash, measured along the wall with local +Z facing into the kitchen.
    /// The tile grid stays anchored to the wall when a section is trimmed around the window.
    private func drawBacksplashStrip(_ b: inout MeshBuilder, left: Double, right: Double, bottom: Double,
                                     top: Double) {
        let rows = 4
        let tileWidth = 1.25, joint = 0.022
        let base = sink.countertopY
        let pitch = (sink.wallCabinetBottomY - base) / Double(rows)

        b.beginSurfaceMaterial(.matte)
        b.color(SIMD3<Float>(0.55, 0.57, 0.58))
        b.box(from: Vec3(left, bottom, 0), to: Vec3(right, top, 0.025))
        b.endMaterial()

        b.beginSurfaceMaterial(.porcelain)
        for row in 0..<rows {
            let y0 = max(bottom, base + Double(row) * pitch + joint / 2)
            let y1 = min(top, base + Double(row + 1) * pitch - joint / 2)
            if y0 >= y1 { continue }
            let offset = Double(row % 2) * tileWidth / 2
            var column = Int(((left + offset) / tileWidth).rounded(.down))
            while Double(column) * tileWidth - offset < right {
                defer { column += 1 }
                let x = Double(column) * tileWidth - offset
                let x0 = max(left, x + joint / 2)
                let x1 = min(right, x + tileWidth - joint / 2)
                if x0 >= x1 { continue }
                let tone = 0.94 + 0.015 * Double((column * 7 + row * 3) % 5)
                b.color(0.77 * tone, 0.84 * tone, 0.87 * tone)
                b.box(from: Vec3(x0, y0, 0.025), to: Vec3(x1, y1, Self.backsplashDepth))
            }
        }
        b.endMaterial()
    }

    // MARK: Day and night

    public mutating func setDaylight(_ day: Bool) {
        daylight = day
        backdrop = WindowFixture.backdrop(daylight: day)
        environment.openReflectionColor = WindowFixture.openReflectionColor(daylight: day)
        lights[LightIndex.window.rawValue] = Self.window.light(daylight: day)
    }

    // MARK: Animation and input

    /// The water samples one clock per frame, so every pass draws the same moment.
    public mutating func beginFrame(time: Double) { water.beginFrame(time: time) }

    public mutating func update(dt: Double, time: Double) -> Bool {
        _ = water.update(time: time)
        return sink.doors.update(dt: dt)
    }

    public func drawTranslucent(into b: inout MeshBuilder, view: Transform) { water.draw(into: &b) }

    public mutating func activate(_ target: Target, time: Double) -> RoomResponse {
        switch target {
        case .faucet: water.toggle(time: time)
        case .sinkDoors: sink.doors.toggle()
        case .window: return .toggleDaylight
        case .nothing: break
        }
        return []
    }

    public var status: String? {
        "Kitchen   G: faucet (\(water.isRunning ? "on" : "off"))   N: \(daylight ? "day" : "night")"
    }

    public mutating func keyDown(_ key: Character, time: Double) {
        if (key == "g" || key == "G") && !faucetKeyHeld {
            faucetKeyHeld = true
            water.toggle(time: time)
        }
    }

    public mutating func keyUp(_ key: Character, time: Double) {
        if key == "g" || key == "G" { faucetKeyHeld = false }
    }
}
