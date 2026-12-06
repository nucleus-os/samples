// The bathroom (rooms/bathroom/bathroom.c): a tiled room with a vanity under a lit mirror, a
// toilet that flushes, and a walk-in shower with running water and steam, behind a window that
// switches between day and night. Its parts are in Toilet, Vanity, Shower, ShowerWater and
// ToiletWater; this file is the scene: the objects, lights, environment, and what clicks and
// keys do.

public struct Bathroom: Room, Sendable {
    public static let id = "bathroom"
    public static let name = "Bathroom"

    /// The scene objects, in the reference's draw order. Movable objects and the figure draw
    /// after the rest.
    public enum Object: SceneObject {
        case room
        case windows
        case towelBar
        case hangingTowel
        case vanityCabinet
        case leftCabinetDoor
        case rightCabinetDoor
        case soap
        case toiletPaper
        case basin
        case faucet
        case sinkDrain
        case mirrorFrame
        case mirrorGlass
        case mirrorLightBars
        /// The room probe sits by the toilet.
        case toilet
        case toiletLid
        case flushButton
        case showerLight
        case showerTray
        case showerFrame
        case showerValve
        case showerDoorHandle
        /// The glass itself is translucent and draws with the water.
        case showerDoorGlass
        /// Mirror light reaches the figure through frosted glass, which softens its silhouette.
        /// The probes draw no translucent layers, so they would see the figure without the
        /// glass, and the steel hinge and threshold would reflect skin.
        case showerFigure
        case showerFloorMat
        case vanityFloorMat

        public typealias Target = Bathroom.Target

        public var name: String {
            switch self {
            case .room: "room"
            case .windows: "windows"
            case .towelBar: "towel bar"
            case .hangingTowel: "hanging towel"
            case .vanityCabinet: "vanity cabinet"
            case .leftCabinetDoor: "left cabinet door"
            case .rightCabinetDoor: "right cabinet door"
            case .soap: "soap"
            case .toiletPaper: "toilet paper"
            case .basin: "basin"
            case .faucet: "faucet"
            case .sinkDrain: "sink drain"
            case .mirrorFrame: "mirror frame"
            case .mirrorGlass: "mirror glass"
            case .mirrorLightBars: "mirror light bars"
            case .toilet: "toilet"
            case .toiletLid: "toilet lid"
            case .flushButton: "flush button"
            case .showerLight: "shower light"
            case .showerTray: "shower tray"
            case .showerFrame: "shower frame"
            case .showerValve: "shower valve"
            case .showerDoorHandle: "shower door handle"
            case .showerDoorGlass: "shower door glass"
            case .showerFigure: "shower figure"
            case .showerFloorMat: "shower floor mat"
            case .vanityFloorMat: "vanity floor mat"
            }
        }

        /// Probes leave out objects too close to them, and small fixtures that would reflect
        /// themselves in the probe they read (the local probe sits just above the basin).
        public var flags: ObjectFlags {
            switch self {
            case .windows, .mirrorLightBars, .showerLight: .dynamicMaterial
            case .basin: .notInProbes
            case .faucet, .sinkDrain: .notInLocalProbe
            case .mirrorGlass, .showerDoorGlass: .pickOnly
            case .toilet, .toiletLid, .flushButton: .notInRoomProbe
            case .showerFigure: [.ownBuffers, .notInProbes]
            default: []
            }
        }

        public var noShadowFrom: LightMask {
            switch self {
            case .mirrorLightBars, .showerFigure: Bathroom.mirrorLights
            case .showerLight: LightMask(light: LightIndex.shower.rawValue)
            default: []
            }
        }

        public var pick: Target? {
            switch self {
            case .windows: .window
            case .leftCabinetDoor, .rightCabinetDoor: .cabinetDoors
            case .faucet: .faucet
            case .mirrorFrame, .mirrorGlass, .mirrorLightBars: .mirror
            case .toiletLid: .toiletLid
            case .flushButton: .flush
            case .showerLight: .showerLight
            case .showerValve: .showerValve
            case .showerDoorHandle, .showerDoorGlass: .showerDoor
            default: nil
            }
        }

        public var isMovable: Bool {
            switch self {
            case .leftCabinetDoor, .rightCabinetDoor, .toiletLid, .showerDoorHandle, .showerDoorGlass: true
            default: false
            }
        }
    }

    /// What a click reports for each clickable part (the reference's PickTarget).
    public enum Target: Int32, PickTarget {
        case nothing, faucet, flush, toiletLid, cabinetDoors, showerValve, showerDoor, mirror, window, showerLight

        public var name: String {
            switch self {
            case .nothing: "nothing"
            case .faucet: "faucet"
            case .flush: "flush button"
            case .toiletLid: "toilet lid"
            case .cabinetDoors: "cabinet doors"
            case .showerValve: "shower valve"
            case .showerDoor: "shower door"
            case .mirror: "mirror and light bars"
            case .window: "day/night window"
            case .showerLight: "shower overhead light"
            }
        }
    }

    /// The lights by index: the mirror's two bars, the shower's, then one per window.
    enum LightIndex: Int {
        case leftMirror, rightMirror, shower, firstWindow
    }

    static let mirrorLights: LightMask = [LightMask(light: LightIndex.leftMirror.rawValue),
                                          LightMask(light: LightIndex.rightMirror.rawValue)]

    // MARK: Layout

    static let rightWindows = [
        WindowFixture(placement: Placement(Vec3(Layout.rightX, 2.75, Layout.showerFront + 2.44), yawDegrees: -90),
                      width: 3.10, height: 2.28),
    ]

    static let shell: RoomLayout = {
        let tiles = TextureName("resources/textures/tiles-wall.bmp")
        let wall = RoomFinish(material: .matte, tint: SIMD3(1, 1, 1), texture: tiles, repeatU: Layout.wallTileWidth,
                              repeatV: Layout.wallTileHeight, tiled: true)
        let floorRepeat = floorTileSize * Double(Layout.floorTilesPerImage)
        return RoomLayout(
            min: Vec3(Layout.leftX, Layout.floorY, Layout.backZ),
            max: Vec3(Layout.rightX, Layout.floorY + Layout.height, Layout.frontZ),
            slabThickness: 0.35, wallThickness: 0.25,
            floor: RoomFinish(material: .matte, tint: SIMD3(0.98, 0.98, 0.99),
                              texture: TextureName("resources/textures/tiles-floor.bmp"), repeatU: floorRepeat,
                              repeatV: floorRepeat, tiled: true, floorTilesPerImage: Layout.floorTilesPerImage),
            backWall: RoomWall(finish: wall),
            rightWall: RoomWall(finish: wall, openings: rightWindows.map {
                WallOpening(along: $0.placement.position.z, y: $0.placement.position.y, width: $0.width, height: $0.height)
            }))
    }()

    /// The vanity against the back wall, and the mirror on the wall above it.
    static let vanity = Vanity(placement: Placement(Vec3(Layout.vanityX, Layout.floorY, Layout.backZ)),
                               mirror: Placement(Vec3(Layout.vanityX, Layout.mirrorCenterY, Layout.backZ)))

    /// Under the window, a towel bar.
    static let towelBarPlacement: Placement = {
        let window = rightWindows[0]
        return window.placement.moved(to: Vec3(0, -window.height / 2 - 0.75, 0))
    }()

    /// The fixture lights lit; the mirror lights shine from the mirror's light bars.
    static let fixtureLights: [Light] = {
        var lights: [Light] = []
        for side in [HingeSide.left, .right] {
            var bar = Light()
            bar.position = SIMD3<Float>(vanity.lightPosition(side))
            bar.stretchAxis = SIMD3<Float>(vanity.barMount(side).along)
            bar.diffuse = SIMD3(0.79, 0.78, 0.75)
            bar.specular = SIMD3(0.51, 0.50, 0.47)
            bar.linear = 0.047
            bar.radius = 0.20
            bar.shadowSearch = 0.14
            bar.stretch = 4.2
            lights.append(bar)
        }
        var shower = Light()
        shower.position = SIMD3<Float>(SIMD3(Layout.showerLightX, Layout.showerLightY, Layout.showerLightZ))
        shower.diffuse = SIMD3(0.90, 0.92, 0.95)
        shower.specular = SIMD3(0.70, 0.72, 0.75)
        shower.linear = 0.020
        shower.quadratic = 0.0065
        shower.radius = 0.40
        shower.shadowSearch = 0.50
        shower.stretch = 1.0
        shower.frosted = true
        lights.append(shower)
        assert(lights.count == LightIndex.firstWindow.rawValue)
        return lights
    }()

    /// The environment apart from what day and night change.
    static let baseEnvironment: SceneEnvironment = {
        var environment = SceneEnvironment()
        environment.roomProbeCenter = SIMD3<Float>(SIMD3(Layout.rightX - 5.75, Layout.floorY + 2.95, Layout.backZ + 3.475))
        environment.localProbeCenter = SIMD3<Float>(vanity.probeCenter)
        environment.openSideLight = SIMD3(0.18, 0.182, 0.188)
        environment.frostedEnclosure = FrostedEnclosure(left: Float(Layout.showerLeft), front: Float(Layout.showerFront),
                                                        bottom: Float(Layout.frostBottom), top: Float(Layout.frostTop))
        shell.setBounds(of: &environment)
        return environment
    }()

    // MARK: State

    /// Orbits half a tile in front of the shower, so trimming the open floor keeps the fixtures
    /// framed.
    public let home = CameraHome(azimuth: 35, elevation: 35, zoom: 1,
                                 center: Vec3(0, Layout.floorY + Layout.height / 2, Layout.showerFront + floorTileSize / 2))

    let figure: FigureModel
    /// 0 down on the seat, 1 resting against the tank.
    private(set) var lid = Hinge(isOpen: true)
    /// The vanity's doors, which open together.
    private(set) var cabinetDoors = Hinge()
    private(set) var showerDoor = Hinge()
    private(set) var toiletWater = ToiletWater()
    private(set) var vanitySink: SinkWater<Vanity.Basin>
    private(set) var showerWater: ShowerWater
    private(set) var mirrorLit = true
    private(set) var showerLightLit = true
    private(set) var daylight = false
    /// G toggles the faucet once per press, however long it is held.
    private(set) var faucetKeyHeld = false

    /// Loads the shower figure from the reference's tree: `resources` is the directory that
    /// holds its `resources/` folder.
    public init(resources: String) throws(FigureModel.LoadError) {
        figure = try FigureModel(contentsOfFile: resources + "/" + Shower.figureFile)
        let placement = Shower.figurePlacement
        let world = figure.vertices.map { vertex in
            SIMD3<Float>(placement.point(Vec3(Double(vertex.position.x), Double(vertex.position.y), Double(vertex.position.z))))
        }
        showerWater = ShowerWater(head: Shower.headMount, positions: world, indices: figure.indices)
        vanitySink = SinkWater(basin: Self.vanity.sinkBasin)
    }

    // MARK: Scene

    public var lights: [Light] {
        var lights = Self.fixtureLights
        if !mirrorLit {
            lights[LightIndex.leftMirror.rawValue] = lights[LightIndex.leftMirror.rawValue].dark
            lights[LightIndex.rightMirror.rawValue] = lights[LightIndex.rightMirror.rawValue].dark
        }
        if !showerLightLit { lights[LightIndex.shower.rawValue] = lights[LightIndex.shower.rawValue].dark }
        return lights + Self.rightWindows.map { $0.light(daylight: daylight) }
    }

    public var environment: SceneEnvironment {
        var environment = Self.baseEnvironment
        environment.openReflectionColor = WindowFixture.openReflectionColor(daylight: daylight)
        return environment
    }

    public var backdrop: Backdrop { WindowFixture.backdrop(daylight: daylight) }
    public var mirror: Mirror? { Self.vanity.mirrorGeometry }
    public var doorway: Doorway? { Shower.doorway(open: showerDoor.open) }

    public func draw(_ object: Object, into b: inout MeshBuilder) {
        let vanity = Self.vanity
        switch object {
        case .room: Self.shell.draw(into: &b)
        case .windows: for window in Self.rightWindows { window.draw(into: &b, daylight: daylight) }
        case .towelBar: b.barAssembly(at: Self.towelBarPlacement, length: 2.38)
        case .hangingTowel: b.hangingTowel(on: BarRod(wall: Self.towelBarPlacement), width: 1.84, thickness: 0.045)
        case .vanityCabinet: vanity.drawCabinet(into: &b)
        case .leftCabinetDoor: vanity.door(.left, open: cabinetDoors.open).draw(into: &b)
        case .rightCabinetDoor: vanity.door(.right, open: cabinetDoors.open).draw(into: &b)
        case .soap: vanity.drawSoap(into: &b)
        case .toiletPaper: vanity.drawToiletPaper(into: &b)
        case .basin: vanity.drawBasin(into: &b)
        case .faucet: vanity.drawFaucet(into: &b)
        case .sinkDrain: vanity.drawDrain(into: &b)
        case .mirrorFrame: vanity.drawMirrorFrame(into: &b)
        case .mirrorGlass: vanity.drawMirrorGlass(into: &b)
        case .mirrorLightBars: vanity.drawLightBars(into: &b, lit: mirrorLit)
        case .toilet: Toilet.draw(into: &b)
        case .toiletLid: Toilet.drawLid(into: &b)
        case .flushButton: Toilet.drawFlushButton(into: &b)
        case .showerLight: Shower.drawLight(into: &b, lit: showerLightLit)
        case .showerTray: Shower.drawTray(into: &b)
        case .showerFrame: Shower.drawFrame(into: &b)
        case .showerValve: Shower.drawValve(into: &b)
        case .showerDoorHandle: Shower.drawDoorHandle(into: &b)
        case .showerDoorGlass: Shower.drawDoorGlass(into: &b)
        case .showerFigure: Shower.drawFigure(figure, into: &b)
        case .showerFloorMat:
            let depth = 1.0
            b.floorMat(at: Shower.doorThreshold.moved(to: Vec3(0, 0, 0.1 + depth / 2)), width: 2.0, depth: depth)
        case .vanityFloorMat:
            let depth = 1.0
            b.floorMat(at: vanity.floorFront.moved(to: Vec3(0, 0, 0.1 + depth / 2)), width: 2.4, depth: depth)
        }
    }

    public func placement(of object: Object) -> Transform {
        switch object {
        case .leftCabinetDoor: Self.vanity.door(.left, open: cabinetDoors.open).transform
        case .rightCabinetDoor: Self.vanity.door(.right, open: cabinetDoors.open).transform
        case .toiletLid: Toilet.lidTransform(open: lid.open)
        case .showerDoorHandle, .showerDoorGlass: Shower.doorPlacement(open: showerDoor.open).transform
        default: .identity
        }
    }

    public func drawMirrorGlass(into b: inout MeshBuilder) { Self.vanity.drawMirrorGlass(into: &b) }

    /// The toilet's water, the faucet's, the shower's water and steam inside the enclosure, its
    /// glass, and the steam drifting over it. The glass panes draw back to front from `view`, as
    /// the reference's renderViewDirectionXZ orders them in its orthographic views.
    public func drawTranslucent(into b: inout MeshBuilder, view: Transform) {
        toiletWater.draw(into: &b)
        vanitySink.draw(into: &b)
        showerWater.drawInside(into: &b)
        // renderViewDirectionXZ in an orthographic view: the view's +Z in the world, which GL
        // holds in Float.
        let viewDirection = SIMD2(Double(Float(view[2, 0])), Double(Float(view[2, 2])))
        Shower.drawGlass(into: &b, viewDirection: viewDirection, doorOpen: showerDoor.open, time: showerWater.time,
                         flow: showerWater.flow)
        showerWater.drawAbove(into: &b)
    }

    // MARK: Animation and input

    public mutating func setDaylight(_ day: Bool) { daylight = day }

    /// The faucet's water samples one clock per frame, so every pass draws the same moment.
    public mutating func beginFrame(time: Double) { vanitySink.beginFrame(time: time) }

    public mutating func update(dt: Double, time: Double) -> Bool {
        toiletWater.update(time: time)
        _ = vanitySink.update(time: time)
        showerWater.advance(dt: dt)
        // Every hinge moves, whichever moved first.
        let lidMoved = lid.update(dt: dt)
        let doorsMoved = cabinetDoors.update(dt: dt)
        let showerDoorMoved = showerDoor.update(dt: dt)
        return lidMoved || doorsMoved || showerDoorMoved
    }

    public mutating func activate(_ target: Target, time: Double) -> RoomResponse {
        switch target {
        case .nothing: return []
        case .faucet: vanitySink.toggle(time: time)
        case .flush: toiletWater.startFlush(time: time)
        case .showerValve: showerWater.toggle()
        case .window: return .toggleDaylight
        case .mirror:
            mirrorLit.toggle()
            return .relight
        case .showerLight:
            showerLightLit.toggle()
            return .relight
        case .toiletLid: lid.toggle()
        case .cabinetDoors: cabinetDoors.toggle()
        case .showerDoor: showerDoor.toggle()
        }
        return []
    }

    public var status: String? {
        "Bathroom   F: flush   L: level (\(toiletWater.status))   G: faucet (\(vanitySink.isRunning ? "on" : "off"))   N: \(daylight ? "day" : "night")"
    }

    public mutating func keyDown(_ key: Character, time: Double) {
        if (key == "g" || key == "G") && !faucetKeyHeld {
            faucetKeyHeld = true
            vanitySink.toggle(time: time)
        } else if key == "l" || key == "L" {
            toiletWater.cyclePreview()
        } else if key == "f" || key == "F" {
            toiletWater.startFlush(time: time)
        }
    }

    public mutating func keyUp(_ key: Character, time: Double) {
        if key == "g" || key == "G" { faucetKeyHeld = false }
    }
}
