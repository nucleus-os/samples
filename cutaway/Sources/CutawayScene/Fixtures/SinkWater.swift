// A faucet running into a basin: the falling stream, its splashes, and a shallow pool that
// rises while the faucet runs and drains after it stops (sink_water.c). The basin describes
// itself through `BasinShape`; the room keeps a `SinkWater` for each faucet and calls it from
// its hooks.

#if canImport(Darwin)
internal import Darwin
#else
internal import Glibc
#endif

/// A basin's inside, in coordinates relative to its placement.
public protocol BasinShape: Sendable {
    /// The height of the basin's inside surface at local `x`, `z`.
    func surfaceY(x: Double, z: Double) -> Double
    /// The outline of a pool whose surface is at local height `level`.
    func footprint(level: Double) -> WaterFootprint
}

public struct SinkBasin<Shape: BasinShape>: Sendable {
    public var placement: Placement
    /// Where the faucet's water leaves it, in world space.
    public var outlet: Vec3
    public var shape: Shape
    /// The wet level relative to the placement.
    public var emptyLevel: Double
    /// How far the pool rises while the faucet runs.
    public var fillRise: Double

    public init(placement: Placement, outlet: Vec3, shape: Shape, emptyLevel: Double, fillRise: Double) {
        self.placement = placement
        self.outlet = outlet
        self.shape = shape
        self.emptyLevel = emptyLevel
        self.fillRise = fillRise
    }

    /// The basin's inside surface height at world `x`, `z`.
    func surfaceY(x: Double, z: Double) -> Double {
        let dx = x - placement.position.x, dz = z - placement.position.z
        let c = cosDegrees(placement.yawDegrees), s = sinDegrees(placement.yawDegrees)
        return placement.position.y + shape.surfaceY(x: c * dx - s * dz, z: s * dx + c * dz)
    }

    /// The world outline of a pool at world height `level`.
    func footprint(level: Double) -> WaterFootprint {
        var footprint = shape.footprint(level: level - placement.position.y)
        let center = placement.point(Vec3(footprint.centerX, 0, footprint.centerZ))
        footprint.centerX = center.x
        footprint.centerZ = center.z
        footprint.yawDegrees += placement.yawDegrees
        return footprint
    }

    /// How long water takes from the outlet to the empty basin.
    var travelTime: Double { SinkWaterMotion.fallTime(from: outlet.y, to: surfaceY(x: outlet.x, z: outlet.z)) }
}

public struct SinkWater<Shape: BasinShape>: Sendable {
    /// One run of the faucet; `stop` is infinite while it runs. Water it emitted keeps falling
    /// through later toggles.
    private struct Pulse: Sendable {
        var start, stop: Double
    }

    public var basin: SinkBasin<Shape>
    /// Faucet runs whose water hasn't drained yet, newest first.
    private var pulses: [Pulse] = []
    /// This frame's clock, from `beginFrame`.
    private var time = 0.0

    public init(basin: SinkBasin<Shape>) { self.basin = basin }

    public var isRunning: Bool { pulses.first.map { !$0.stop.isFinite } ?? false }
    /// Whether any water is left to draw.
    public var hasWater: Bool { !pulses.isEmpty }

    /// Turns the faucet on or off at `time`. Water already falling keeps falling.
    public mutating func toggle(time: Double) {
        if isRunning {
            pulses[0].stop = time
        } else {
            pulses.insert(Pulse(start: time, stop: .infinity), at: 0)
        }
    }

    /// The room's `beginFrame`: samples the clock once, so every pass draws the same moment.
    public mutating func beginFrame(time: Double) { self.time = time }

    /// The room's `update`: forgets water that has drained by `time`. Returns whether any is
    /// left.
    public mutating func update(time: Double) -> Bool {
        let cutoff = time - basin.travelTime - SinkWaterMotion.drainSeconds
        pulses.removeAll { $0.stop <= cutoff }
        return !pulses.isEmpty
    }

    /// The stream, splashes and pool, from the room's `drawTranslucent`.
    public func draw(into b: inout MeshBuilder) {
        guard !pulses.isEmpty else { return }
        let outlet = basin.outlet
        let wetness = wetness(travel: basin.travelTime)
        let level = basin.placement.position.y + basin.emptyLevel + basin.fillRise * wetness
        let hitY = max(basin.surfaceY(x: outlet.x, z: outlet.z), level)
        let impact = Vec3(outlet.x, hitY, outlet.z)
        let travel = SinkWaterMotion.fallTime(from: outlet.y, to: hitY)
        // The reference brackets this in glPushAttrib/glPopAttrib: the enables, depth mask and
        // material it sets here are its own, and the current attributes come back afterwards.
        b.withSavedAttributes { b in
            b.blendOver()
            b.depthMask(false)
            b.enable(.cullFace)
            b.cullBackFaces()

            if wetness > 0 { drawPool(&b, impact: impact, wetness: wetness, level: level) }

            b.beginWater(.stream)
            for pulse in pulses {
                drawStream(&b, outlet: outlet, youngest: max(0, time - pulse.stop),
                           oldest: min(travel, time - pulse.start))
            }
            b.endWater()

            // Fixed-function lighting: linear colours, with emission standing in for indirect
            // light.
            b.enable(.lighting)
            b.material(.specular(SinkWaterMotion.waterSpecular))
            b.material(.shininess(66))
            b.material(.emission(SIMD4(0.07, 0.08, 0.09, 1)))
            b.color(SIMD4<Float>(0.65, 0.74, 0.75, 0.44))
            for pulse in pulses { drawSplash(&b, impact: impact, pulse: pulse, travel: travel) }
        }
    }

    /// How full the basin is, 0 to 1. Accumulation stops once a pulse's last water reaches it.
    private func wetness(travel: Double) -> Double {
        var wetness = 0.0
        for pulse in pulses {
            let arrived = min(time - travel, pulse.stop) - pulse.start
            let elapsed = time - pulse.stop - travel
            let wet = smoothstep(arrived / SinkWaterMotion.fillSeconds)
                * (1 - smoothstep(elapsed / SinkWaterMotion.drainSeconds))
            wetness = max(wetness, wet)
        }
        return wetness
    }

    private func drawStream(_ b: inout MeshBuilder, outlet: Vec3, youngest: Double, oldest: Double) {
        let segments = 24
        guard oldest > youngest else { return }
        for segment in 0..<segments {
            let first = youngest + (oldest - youngest) * Double(segment) / Double(segments)
            let next = youngest + (oldest - youngest) * Double(segment + 1) / Double(segments)
            b.primitive(.quadStrip) { b in
                for angle in stride(from: 0, through: fullTurn, by: 30) {
                    streamVertex(&b, outlet: outlet, age: next, angle: angle)
                    streamVertex(&b, outlet: outlet, age: first, angle: angle)
                }
            }
        }
    }

    private func streamVertex(_ b: inout MeshBuilder, outlet: Vec3, age: Double, angle: Int) {
        let exitSpeed = SinkWaterMotion.exitSpeed, gravity = SinkWaterMotion.gravity
        let speed = exitSpeed + gravity * age
        let y = outlet.y - age * (exitSpeed + gravity * age / 2)
        let shimmer = 1 + 0.045 * sin(88 * age - 39 * time + Double(angle) * 0.035)
        let radius = 0.052 * (exitSpeed / speed).squareRoot() * shimmer
        let x = cosDegrees(Double(angle)), z = sinDegrees(Double(angle))
        b.normal(x, 0.07 * sin(72 * age - 31 * time), z)
        b.texCoord(1.8 * radius, 0.90)
        b.vertex(outlet.x + radius * x, y, outlet.z + radius * z)
    }

    private func drawSplash(_ b: inout MeshBuilder, impact: Vec3, pulse: Pulse, travel: Double) {
        let sinceImpact = time - pulse.start - travel
        if sinceImpact < 0 { return }

        for drop in 0..<5 {
            let phase = sinceImpact - 0.024 * Double(drop)
            if phase < 0 { continue }
            let age = fmod(phase, 0.13 + 0.013 * Double(drop))
            let emitted = time - age - travel
            if age >= SinkWaterMotion.splashLifetime || emitted > pulse.stop { continue }

            let direction = 67 * drop
            let spread = (0.67 + 0.09 * Double(drop)) * age
            let x = impact.x + spread * cosDegrees(Double(direction))
            let z = impact.z + spread * sinDegrees(Double(direction))
            let y = impact.y + 0.012 + age * (1.35 + 0.10 * Double(drop) - SinkWaterMotion.gravity * age / 2)
            if y <= basin.surfaceY(x: x, z: z) { continue }

            b.withSavedTransform { b in
                b.translate(x, y, z)
                b.sphere(radius: 0.011 + 0.002 * Double(drop % 3), slices: 8, stacks: 5)
            }
        }
    }

    private func drawPool(_ b: inout MeshBuilder, impact: Vec3, wetness: Double, level: Double) {
        let rise = 0.010
        let footprint = basin.footprint(level: level)
        let mesh = WaterPoolMesh(
            surface: footprint, contact: basin.footprint(level: level + rise), meniscusHeight: rise,
            opacity: smoothstep(wetness / 0.25), normalStep: 0.005, rings: 20, angleStep: 12)
        let time = time
        b.beginPool(.sinkPool, level: level, footprint: footprint)
        b.waterPool(mesh) { x, z in
            let r = footprint.radius(x: x, z: z)
            let distance = hypot(x - impact.x, z - impact.z)
            let edge = 1 - smoothstep((r - 0.77) / 0.20)
            let ripple = 0.0055 * exp(-4.2 * distance) * sin(54 * distance - 29 * time)
            return level + edge * ripple
        }
        b.endWater()
    }
}

/// The constants of falling faucet water.
private enum SinkWaterMotion {
    static let exitSpeed = 1.6, gravity = 20.0
    static let splashLifetime = 0.19
    static let fillSeconds = 1.45
    static let drainSeconds = 1.55
    static let waterSpecular = SIMD4<Float>(0.55, 0.55, 0.55, 1)

    /// How long water leaving at height `outletY` takes to fall to `level`.
    static func fallTime(from outletY: Double, to level: Double) -> Double {
        let drop = max(0, outletY - level)
        return 2 * drop / (exitSpeed + (exitSpeed * exitSpeed + 2 * gravity * drop).squareRoot())
    }
}
