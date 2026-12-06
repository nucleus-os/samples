// The sauna (rooms/sauna/sauna.c): a plank-lined room with two tiers of oak benches, an amber
// light strip under each seat, and steam drifting through it. It has nothing to click; its only
// animation is the steam.

#if canImport(Darwin)
internal import Darwin
#else
internal import Glibc
#endif

public struct Sauna: Room {
    public static let id = "sauna"
    public static let name = "Sauna"

    /// The scene objects, in the reference's draw order.
    public enum Object: SceneObject {
        case shell
        case tieredBenches
        case lowerBenchStrip
        case upperBenchStrip

        public typealias Target = NoTarget

        public var name: String {
            switch self {
            case .shell: "shell"
            case .tieredBenches: "tiered benches"
            case .lowerBenchStrip: "lower bench strip"
            case .upperBenchStrip: "upper bench strip"
            }
        }

        /// A strip casts no shadow from its own light.
        public var noShadowFrom: LightMask {
            switch self {
            case .lowerBenchStrip: LightMask(light: BenchTier.lower.stripLight)
            case .upperBenchStrip: LightMask(light: BenchTier.upper.stripLight)
            case .shell, .tieredBenches: []
            }
        }
    }

    // MARK: Layout

    static let height = 8.6
    /// The plank texture contains eight boards running along V.
    static let planks = TextureName("resources/textures/sauna-planks.bmp")
    static let oak = TextureName("resources/textures/vanity-oak.bmp")
    static let layout: RoomLayout = {
        let walls = RoomFinish(material: .wood, tint: SIMD3(0.91, 0.89, 0.84), texture: planks, repeatU: 7.0,
                               repeatV: height)
        return RoomLayout(
            min: Vec3(-2 * floorTileSize, 0, -1.5 * floorTileSize),
            max: Vec3(2 * floorTileSize, height, 1.5 * floorTileSize),
            slabThickness: 0.35, wallThickness: 0.25,
            floor: RoomFinish(material: .wood, tint: SIMD3(0.75, 0.74, 0.70), texture: planks, repeatU: 7.0,
                              repeatV: 10.5),
            backWall: RoomWall(finish: walls),
            rightWall: RoomWall(finish: walls))
    }()

    static let seatThickness = 0.29, riserSetback = 0.36

    /// The two bench tiers, front to back.
    enum BenchTier: Int, CaseIterable {
        case lower, upper

        /// The seat's top.
        var height: Double {
            switch self {
            case .lower: 1.65
            case .upper: 3.30
            }
        }

        /// The seat's front edge (z).
        var front: Double {
            switch self {
            case .lower: -0.08
            case .upper: -2.52
            }
        }

        /// The index of the light under its seat.
        var stripLight: Int { Sauna.firstStripLight + rawValue }

        /// The light strip under the seat's front edge, facing down and out.
        var stripMount: MountFrame {
            MountFrame(parent: Placement(), origin: Vec3(0, height - Sauna.seatThickness - 0.065, front - 0.085),
                       along: Vec3(1, 0, 0), outward: Vec3(0, -0.8, 0.6))
        }
    }

    /// Light 0 is overhead; the strips follow, one per tier.
    static let firstStripLight = 1

    // MARK: Scene

    public let home = CameraHome(azimuth: 35, elevation: 35, zoom: 1, center: Vec3(0, 3.1, 0))
    public let lights: [Light]
    public let environment: SceneEnvironment
    public let backdrop = Backdrop(bottom: SIMD3(0.046, 0.036, 0.033), top: SIMD3(0.135, 0.105, 0.09))

    /// The scene clock at this frame's start, which the steam is drawn at.
    private var steamTime = 0.0

    public init() {
        var overhead = Light()
        overhead.position = SIMD3(1.4, Float(Self.height - Double(Float(0.86))), 0.61)
        overhead.diffuse = SIMD3(0.34, 0.22, 0.15)
        overhead.specular = SIMD3(0.22, 0.14, 0.09)
        overhead.linear = 0.038
        overhead.radius = 0.50
        overhead.shadowSearch = 0.42
        overhead.stretch = 1
        var lights = [overhead]
        for tier in BenchTier.allCases {
            let frame = tier.stripMount
            var strip = Light()
            strip.position = SIMD3<Float>(frame.point(Vec3(0, 0, 0.11)))
            strip.inward = SIMD3<Float>(frame.outward)
            strip.stretchAxis = SIMD3<Float>(frame.along)
            strip.diffuse = SIMD3(1.70, 0.73, 0.23)
            strip.specular = SIMD3(0.34, 0.15, 0.05)
            strip.linear = 0.12
            strip.quadratic = 0.095
            strip.radius = 0.26
            strip.shadowSearch = 0.22
            strip.stretch = 12
            assert(lights.count == tier.stripLight)
            lights.append(strip)
        }
        self.lights = lights

        var environment = SceneEnvironment()
        environment.roomProbeCenter = SIMD3(0, 3.87, 0.44)
        environment.localProbeCenter = SIMD3(0, 3.87, -1.75)
        environment.openSideLight = SIMD3(0.085, 0.066, 0.055)
        environment.openReflectionColor = SIMD3(0.14, 0.105, 0.09)
        Self.layout.setBounds(of: &environment)
        self.environment = environment
    }

    public func draw(_ object: Object, into b: inout MeshBuilder) {
        switch object {
        case .shell: Self.layout.draw(into: &b)
        case .tieredBenches: drawBenches(into: &b)
        case .lowerBenchStrip: drawStrip(.lower, into: &b)
        case .upperBenchStrip: drawStrip(.upper, into: &b)
        }
    }

    private func drawBenches(into b: inout MeshBuilder) {
        let layout = Self.layout
        let left = layout.min.x + 0.015, right = layout.max.x - 0.015
        let back = layout.min.z
        let boardCount = 4
        let boardGap = 0.025

        b.beginSurfaceMaterial(.wood)
        for tier in BenchTier.allCases {
            let top = tier.height, front = tier.front
            let seatBack = tier == .upper ? back : BenchTier.upper.front - Self.riserSetback
            let riserBottom = tier == .upper ? BenchTier.lower.height : layout.min.y
            let underside = top - Self.seatThickness
            b.color(0.89, 0.73, 0.55)
            b.texturedBox(Self.oak, repeatSize: 3.2, from: Vec3(left, riserBottom, back),
                          to: Vec3(right, underside, front - Self.riserSetback))

            b.color(1.0, 0.88, 0.70)
            let pitch = (front - seatBack + boardGap) / Double(boardCount)
            for board in 0..<boardCount {
                let z = seatBack + Double(board) * pitch
                b.texturedBox(Self.oak, repeatSize: 3.2, from: Vec3(left, underside, z),
                              to: Vec3(right, top, z + pitch - boardGap))
            }
        }
        b.endMaterial()
    }

    private func drawStrip(_ tier: BenchTier, into b: inout MeshBuilder) {
        let amber = SIMD4<Float>(6.2, 2.5, 0.63, 1)
        let length = Self.layout.max.x - Self.layout.min.x - 0.36
        b.lightBar(tier.stripMount, length: length, emission: amber, lit: true)
    }

    // MARK: Steam

    public mutating func beginFrame(time: Double) { steamTime = time }

    /// Steam animates without changing opaque objects or pick targets.
    public mutating func update(dt: Double, time: Double) -> Bool { false }

    public func drawTranslucent(into b: inout MeshBuilder, view: Transform) {
        let steam = steam()
        b.beginSteam(time: steamTime, opacity: 1)
        b.drawParticles(steam)
        b.endLayer()
    }

    /// This frame's steam: puffs staggered across the room, so even the far corners carry some.
    func steam() -> ParticleList {
        let columns = 4, rows = 3, layers = 3
        let layout = Self.layout
        var steam = ParticleList()
        for i in 0..<(columns * rows * layers) {
            let column = i % columns, row = i / columns % rows, layer = i / (columns * rows)
            let (phase, seed) = particleCycle(time: steamTime, index: i, life: 13.0, family: 731)
            let size = 1.75 + 0.55 * random01(seed, 0) + 0.25 * phase
            let sway = sin(2 * Double.pi * (phase + random01(seed, 1)))
            let u = (Double(column) + 0.25 + 0.5 * random01(seed, 2)) / Double(columns)
            let v = (Double(row) + 0.25 + 0.5 * random01(seed, 3)) / Double(rows)
            let x = layout.min.x + size + u * (layout.max.x - layout.min.x - 2 * size) + 0.33 * sway
            let z = layout.min.z + size + v * (layout.max.z - layout.min.z - 2 * size)
            let surface = z < BenchTier.upper.front ? BenchTier.upper.height
                : z < BenchTier.lower.front ? BenchTier.lower.height : layout.min.y
            let low = surface + 0.72 * size, high = layout.max.y - 0.72 * size
            let height = (Double(layer) + 0.12 + 0.32 * random01(seed, 4) + 0.49 * phase) / Double(layers)
            let center = Vec3(x, low + height * (high - low), z)
            let alpha = (0.21 + 0.11 * random01(seed, 5)) * sin(Double.pi * phase)
            steam.addSteam(center, size: size, phase: phase, seed: seed, noiseScale: 0.9, alpha: alpha)
        }
        return steam
    }
}
