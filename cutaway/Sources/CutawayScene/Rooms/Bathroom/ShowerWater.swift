// Running shower water (rooms/bathroom/shower_water.c): rain-head streams traced once against
// the figure, run-off and trickles down the glass, splashes, the film flowing across the tray to
// the drain, and steam. The streams are fixed at load; splashes and steam are functions of the
// water clock, built when they draw.

#if canImport(Darwin)
internal import Darwin
#else
internal import Glibc
#endif

extension Bathroom {
    struct ShowerWater: Sendable {
        /// Water moves in world units (about 0.31 m each) and seconds.
        static let gravity = 31.0
        static let filmY = Layout.trayY + 0.005
        static let drainX = Layout.rightX - Layout.showerWidth / 2
        static let nozzles = 150
        static let maxBounces = 3
        static let splashSlots = 3

        /// Particle kinds shared with the rain shader. A halo is the fine spray around a stream.
        enum Kind: Int {
            case stream, drip, droplet, halo
        }

        /// Water in free fall.
        struct Flight {
            var origin, velocity: Vec3

            func point(at t: Double) -> Vec3 {
                var p = origin + velocity * t
                p.y -= 0.5 * gravity * t * t
                return p
            }

            func velocity(at t: Double) -> Vec3 { Vec3(velocity.x, velocity.y - gravity * t, velocity.z) }

            /// Seconds until it comes down to the floor film.
            var landing: Double {
                let drop = fmax(0, origin.y - filmY)
                return (velocity.y + (velocity.y * velocity.y + 2 * gravity * drop).squareRoot()) / gravity
            }

            /// Seconds until it reaches the glass or a wall, and that surface's inward normal.
            var containment: (time: Double, normal: Vec3) {
                let bounds: [4 of Double] = [Layout.showerLeft + 0.03, Layout.showerOrigin.x - 0.02,
                                             Layout.showerOrigin.z + 0.02, Layout.showerFront - 0.03]
                var first = Double.infinity
                var normal = Vec3.zero
                for side in 0..<4 {
                    let axis = side < 2 ? 0 : 2
                    let toward = side % 2 != 0 ? velocity[axis] : -velocity[axis]
                    if toward <= 1e-9 { continue }
                    let t = abs(bounds[side] - origin[axis]) / toward
                    if t < first {
                        first = t
                        normal = .zero
                        normal[axis] = side % 2 != 0 ? -1 : 1
                    }
                }
                return (first, normal)
            }
        }

        /// Where water lands: on the tray, or on the figure or glass (`body`) with the surface's
        /// normal.
        struct Impact: Sendable {
            var position: Vec3
            var normal = Vec3(0, 1, 0)
            var speed: Double
            var body: Bool
        }

        /// The rain head's nozzle face, and where its central jet lands.
        let nozzleCenter: Vec3
        let rainLanding: Vec3
        /// The streams' ribbons, traced once (the reference's stream buffer).
        let streams: [Particle]
        let impacts: [Impact]
        /// The impacts on the figure and the glass.
        let bodyImpacts: [Int]

        private(set) var valveOn = true
        /// 0 to 1: how far the valve has opened.
        private(set) var flow = 1.0
        /// The water clock, which advances with the animation and wraps every hour.
        private(set) var time = 0.0

        /// Traces each nozzle's stream from the rain head `head` against the figure's triangles
        /// (`positions` in world space, `indices` three per triangle).
        init(head: MountFrame, positions: [SIMD3<Float>], indices: [UInt32]) {
            nozzleCenter = head.origin
            let central = Flight(origin: nozzleCenter, velocity: head.outward * 7.5)
            rainLanding = central.point(at: central.landing)

            var tracer = Tracer(positions: positions, indices: indices)
            for i in 0..<Self.nozzles {
                let fraction = ((Double(i) + 0.5) / Double(Self.nozzles)).squareRoot()
                let radius = 0.47 * fraction, angle = Double(i) * 137.508 * Double.pi / 180
                let spread = 0.035 + 0.085 * fraction
                let jitterAngle = 2 * Double.pi * random01(UInt32(i), 2), jitter = 0.018 * random01(UInt32(i), 3)
                let speed = 6.5 + 2.0 * random01(UInt32(i), 4)
                let origin = head.point(Vec3(radius * cos(angle), radius * sin(angle), 0.004))
                let direction = head.direction(Vec3(spread * cos(angle) + jitter * cos(jitterAngle),
                                                    spread * sin(angle) + jitter * sin(jitterAngle), 1))
                let flight = Flight(origin: origin, velocity: normalize(direction) * speed)
                tracer.trace(flight, start: 0, kind: .stream, seed: mix32(UInt32(i + 1)), bounce: 0)
            }
            var streams: [Particle] = []
            streams.reserveCapacity(tracer.streams.items.count)
            for i in 0..<tracer.streams.items.count { streams.append(tracer.streams.items[i]) }
            self.streams = streams
            impacts = tracer.impacts
            bodyImpacts = tracer.impacts.indices.filter { tracer.impacts[$0].body }
        }

        mutating func toggle() { valveOn.toggle() }

        mutating func advance(dt: Double) {
            flow = valveOn ? fmin(1, flow + dt / 0.65) : fmax(0, flow - dt / 0.65)
            // Wrapping long runs keeps the shaders' timing precise.
            time = fmod(time + dt, 3600)
        }

        // MARK: Drawing

        /// Inside the enclosure, before the glass: the floor film, the streams and splashes, and
        /// the steam (`showerWaterDrawInside`).
        func drawInside(into b: inout MeshBuilder) {
            if flow == 0 { return }
            drawFloorFilm(&b)
            b.withSavedAttributes { b in
                b.beginShowerRain(time: time, flow: flow)
                b.drawParticles(streamList())
                b.drawParticles(splashes())
                b.endLayer()
            }
            b.withSavedAttributes { b in
                b.beginSteam(time: time, opacity: flow)
                b.drawParticles(steam())
                b.endLayer()
            }
        }

        /// Steam rising out over the glass, after it (`showerWaterDrawAbove`).
        func drawAbove(into b: inout MeshBuilder) {
            if flow == 0 { return }
            b.withSavedAttributes { b in
                b.beginSteam(time: time, opacity: flow)
                b.drawParticles(drift())
                b.endLayer()
            }
        }

        private func drawFloorFilm(_ b: inout MeshBuilder) {
            let rain = SIMD4<Float>(Float(rainLanding.x), Float(rainLanding.z), 1.0, 0.55)
            let drain = SIMD3<Float>(Float(Self.drainX - Layout.drainHalfLength), Float(Self.drainX + Layout.drainHalfLength),
                                     Float(Layout.drainZ))
            let left = Layout.showerLeft + 0.065, front = Layout.showerFront - 0.065
            let right = Layout.showerOrigin.x, back = Layout.showerOrigin.z
            b.withSavedAttributes { b in
                b.beginShowerFloor(time: time, rain: rain, drain: drain, flow: flow)
                b.primitive(.quads) { b in
                    b.normal(0, 1, 0)
                    b.texCoord(left, front)
                    b.vertex(left, Self.filmY, front)
                    b.texCoord(right, front)
                    b.vertex(right, Self.filmY, front)
                    b.texCoord(right, back)
                    b.vertex(right, Self.filmY, back)
                    b.texCoord(left, back)
                    b.vertex(left, Self.filmY, back)
                }
                b.endLayer()
            }
        }

        /// The traced streams as a particle list. Every value goes through Double and back,
        /// which is exact.
        func streamList() -> ParticleList {
            var list = ParticleList()
            for p in streams {
                list.addVertex(Vec3(p.position), axis: Vec3(p.axis), cornerX: Double(p.corner.x), cornerY: Double(p.corner.y),
                               halfWidth: Double(p.corner.z), halfLength: Double(p.corner.w),
                               data: Vec3(Double(p.data.x), Double(p.data.y), Double(p.data.z)), color: SIMD4<Double>(p.color))
            }
            return list
        }

        /// Each impact throws a few droplets at a time; a droplet slot relaunches every period
        /// with a fresh speed and direction. Floor splashes leap up, body spray leaves along the
        /// skin.
        func splashes() -> ParticleList {
            var splashes = ParticleList()
            for (i, impact) in impacts.enumerated() {
                let energy = fmin(1, impact.speed / 20)
                for slot in 0..<Self.splashSlots {
                    let key = UInt32(truncatingIfNeeded: i * Self.splashSlots + slot)
                    let period = 0.24 + 0.24 * random01(key, 1)
                    let shifted = time + period * random01(key, 2)
                    let cycle = UInt32((shifted / period).rounded(.down))
                    let age = shifted - Double(cycle) * period
                    let launch = mix32(key &* 977 &+ cycle)
                    let angle = 2 * Double.pi * random01(launch, 3)
                    let rise = (0.6 + 2.8 * random01(launch, 4)) * energy + 0.4
                    let spread = (0.4 + 1.5 * random01(launch, 5)) * (0.4 + 0.6 * energy)
                    var v = Vec3(spread * cos(angle), rise, spread * sin(angle))
                    if impact.body {
                        for k in 0..<3 { v[k] = 0.55 * v[k] + impact.normal[k] * rise * 0.8 }
                    }
                    var p = Vec3.zero
                    for k in 0..<3 { p[k] = impact.position[k] + v[k] * age }
                    p.y -= 0.5 * Self.gravity * age * age
                    v.y -= Self.gravity * age
                    if p.y < Self.filmY { continue }
                    let speed = dot(v, v).squareRoot()
                    let axis = Vec3(v.x / speed, v.y / speed, v.z / speed)
                    let radius = 0.007 + 0.007 * random01(launch, 6)
                    // Stretched along the motion, as a camera's exposure would.
                    splashes.addSprite(p, axis: axis, halfWidth: radius, halfLength: radius + speed * 0.008,
                                       data: Vec3(age, Double(Kind.droplet.rawValue), random01(launch, 7)),
                                       color: SIMD4(1, 1, 1, 0.8 * (1 - age / period).squareRoot()))
                }
            }
            return splashes
        }

        /// A puff kept off the outside of the right and back walls.
        private static func addSteam(_ list: inout ParticleList, _ center: Vec3, size: Double, phase: Double, seed: UInt32,
                                     noiseScale: Double, alpha: Double) {
            let p = Vec3(fmin(center.x, Layout.showerOrigin.x - 0.7 * size), center.y,
                         fmax(center.z, Layout.showerOrigin.z + 0.7 * size))
            list.addSteam(p, size: size, phase: phase, seed: seed, noiseScale: noiseScale, alpha: alpha)
        }

        /// The steam inside the enclosure.
        func steam() -> ParticleList {
            var steam = ParticleList()
            let filmY = Self.filmY
            // Fine spray kicked up where the rain lands around the figure's feet.
            for i in 0..<16 {
                let (phase, seed) = particleCycle(time: time, index: i, life: 1.8, family: 1)
                let angle = 2 * Double.pi * random01(seed, 1), reach = 0.35 + 0.65 * random01(seed, 2)
                let out = reach + 0.35 * phase
                let p = Vec3(nozzleCenter.x + out * cos(angle), filmY + 0.15 + 0.35 * random01(seed, 3) + 0.3 * phase,
                             nozzleCenter.z + out * sin(angle))
                Self.addSteam(&steam, p, size: 0.28 + 0.5 * phase, phase: phase, seed: seed, noiseScale: 1.6,
                              alpha: 0.26 * sin(Double.pi * phase))
            }
            // Mist bursting off the head and shoulders where the rain breaks on them.
            if !bodyImpacts.isEmpty {
                for i in 0..<18 {
                    let (phase, seed) = particleCycle(time: time, index: i, life: 0.75, family: 5)
                    let impact = impacts[bodyImpacts[Int(seed % UInt32(bodyImpacts.count))]]
                    let lift = 0.05 + 0.18 * phase
                    let p = Vec3(impact.position.x + lift * impact.normal.x,
                                 impact.position.y + lift * impact.normal.y - 0.12 * phase,
                                 impact.position.z + lift * impact.normal.z)
                    Self.addSteam(&steam, p, size: 0.12 + 0.26 * phase, phase: phase, seed: seed, noiseScale: 1.8,
                                  alpha: 0.20 * sin(Double.pi * phase))
                }
            }
            // Haze carried down inside the rain column, catching the shower light.
            for i in 0..<10 {
                let (phase, seed) = particleCycle(time: time, index: i, life: 2.6, family: 2)
                let angle = 2 * Double.pi * random01(seed, 1), reach = 0.45 * random01(seed, 2)
                let p = Vec3(nozzleCenter.x + reach * cos(angle), nozzleCenter.y - 0.6 - 4.8 * random01(seed, 3) - 0.8 * phase,
                             nozzleCenter.z + reach * sin(angle))
                Self.addSteam(&steam, p, size: 0.5 + 0.3 * phase, phase: phase, seed: seed, noiseScale: 1.2,
                              alpha: 0.13 * sin(Double.pi * phase))
            }
            // Steam rising through the enclosure, thickening as it collects under the open top.
            for i in 0..<24 {
                let (phase, seed) = particleCycle(time: time, index: i, life: 8.5, family: 3)
                let toward = 0.45 * (1 - phase)
                let x = Layout.showerLeft + 0.7 + (Layout.showerWidth - 1.4) * random01(seed, 1)
                let z = Layout.showerOrigin.z + 0.7 + (Layout.showerDepth - 1.4) * random01(seed, 2)
                let swirl = 2 * Double.pi * (0.7 * phase + random01(seed, 3))
                let p = Vec3(x + toward * (nozzleCenter.x - x) + 0.35 * sin(swirl),
                             filmY + 0.4 + phase * (Layout.glassTop - filmY - 0.2),
                             z + toward * (nozzleCenter.z - z) + 0.3 * cos(swirl))
                Self.addSteam(&steam, p, size: 0.6 + 1.0 * phase, phase: phase, seed: seed, noiseScale: 1.0,
                              alpha: (0.08 + 0.26 * phase) * pow(sin(Double.pi * phase), 0.6))
            }
            return steam
        }

        /// Steam spilling over the glass and drifting into the room past the shower light.
        func drift() -> ParticleList {
            var drift = ParticleList()
            for i in 0..<20 {
                let (phase, seed) = particleCycle(time: time, index: i, life: 11, family: 4)
                let x = Layout.showerLeft + 0.5 + (Layout.showerWidth - 1.0) * random01(seed, 1)
                let z = Layout.showerOrigin.z + 0.5 + (Layout.showerDepth - 1.0) * random01(seed, 2)
                let swirl = 2 * Double.pi * (0.4 * phase + random01(seed, 3))
                let spill = 1.6 * phase * random01(seed, 4)
                let p = Vec3(x - spill + 0.3 * sin(swirl), Layout.glassTop - 0.55 + 0.95 * phase.squareRoot(),
                             z + spill + 0.3 * cos(swirl))
                Self.addSteam(&drift, p, size: 0.75 + 1.25 * phase, phase: phase, seed: seed, noiseScale: 0.8,
                              alpha: 0.30 * pow(sin(Double.pi * phase), 1.4))
            }
            return drift
        }
    }
}

// MARK: Tracing

extension Bathroom.ShowerWater {
    /// A figure triangle, in Float as the reference keeps it.
    private struct Triangle {
        var a, e1, e2, normal: SIMD3<Float>
        var minX, maxX, minZ, maxZ: Float

        init(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ c: SIMD3<Float>) {
            self.a = a
            e1 = b - a
            e2 = c - a
            var normal = SIMD3<Float>(e1.y * e2.z - e1.z * e2.y, e1.z * e2.x - e1.x * e2.z, e1.x * e2.y - e1.y * e2.x)
            let length = (normal.x * normal.x + normal.y * normal.y + normal.z * normal.z).squareRoot()
            normal /= length > 0 ? length : 1
            self.normal = normal
            minX = Swift.min(a.x, Swift.min(b.x, c.x))
            maxX = Swift.max(a.x, Swift.max(b.x, c.x))
            minZ = Swift.min(a.z, Swift.min(b.z, c.z))
            maxZ = Swift.max(a.z, Swift.max(b.z, c.z))
        }

        /// Möller–Trumbore: where along `from + s · along`, s in 0…1, the segment crosses it.
        func hit(from: Vec3, along: Vec3) -> Double? {
            let e1 = Vec3(Double(self.e1.x), Double(self.e1.y), Double(self.e1.z))
            let e2 = Vec3(Double(self.e2.x), Double(self.e2.y), Double(self.e2.z))
            let p = cross(along, e2)
            let det = dot(e1, p)
            if abs(det) < 1e-12 { return nil }
            let toStart = Vec3(from.x - Double(a.x), from.y - Double(a.y), from.z - Double(a.z))
            let u = dot(toStart, p) / det
            if u < 0 || u > 1 { return nil }
            let q = cross(toStart, e1)
            let v = dot(along, q) / det
            if v < 0 || u + v > 1 { return nil }
            let s = dot(e2, q) / det
            return s > 1e-6 && s <= 1 ? s : nil
        }
    }

    /// The load-time trace: the figure's triangles, and the ribbons and impacts it produces.
    private struct Tracer: ~Copyable {
        private let triangles: [Triangle]
        private var candidates: [Int] = []
        var streams = ParticleList()
        var impacts: [Impact] = []

        init(positions: [SIMD3<Float>], indices: [UInt32]) {
            var triangles: [Triangle] = []
            triangles.reserveCapacity(indices.count / 3)
            for i in 0..<(indices.count / 3) {
                triangles.append(Triangle(positions[Int(indices[3 * i])], positions[Int(indices[3 * i + 1])],
                                          positions[Int(indices[3 * i + 2])]))
            }
            self.triangles = triangles
        }

        /// One ribbon along the flight: its data carries the seconds since the water left the
        /// nozzle, so the shader's breakup pattern travels down with it. The ends taper into the
        /// nozzle and the splash, and the width grows by `spreading` per second of flight.
        mutating func addRibbon(_ f: Flight, start: Double, duration: Double, kind: Kind, seed: UInt32, halfWidth: Double,
                                spreading: Double, opacity: Double) {
            let segments = Int(fmin(14, fmax(2, (duration / 0.035).rounded(.up))))
            let seedValue = random01(seed, 1)
            for s in 0..<segments {
                for k in 0..<4 {
                    let t = duration * Double(s + (k >= 2 ? 1 : 0)) / Double(segments)
                    let p = f.point(at: t), v = f.velocity(at: t)
                    let speed = dot(v, v).squareRoot()
                    let axis = Vec3(v.x / speed, v.y / speed, v.z / speed)
                    let taper = fmin(1, fmin((t + 0.012) / 0.03, (duration - t + 0.004) / 0.03))
                    streams.addVertex(p, axis: axis, cornerX: k == 1 || k == 2 ? 1 : -1, cornerY: 0,
                                      halfWidth: halfWidth * (1 + spreading * (start + t)), halfLength: 0,
                                      data: Vec3(start + t, Double(kind.rawValue), seedValue),
                                      color: SIMD4(1, 1, 1, opacity * taper))
                }
            }
        }

        /// Follows water until it reaches the floor or the figure. Water that strikes the
        /// figure slows against the skin and leaves again, mostly outward and down, as run-off.
        /// Water that reaches the glass or a wall runs down it.
        mutating func trace(_ f: Flight, start: Double, kind: Kind, seed: UInt32, bounce: Int) {
            let (containment, wall) = f.containment
            let landing = fmin(f.landing, containment)
            let first = f.point(at: 0), last = f.point(at: landing)
            let minX = fmin(first.x, last.x) - 0.01, maxX = fmax(first.x, last.x) + 0.01
            let minZ = fmin(first.z, last.z) - 0.01, maxZ = fmax(first.z, last.z) + 0.01
            candidates.removeAll(keepingCapacity: true)
            for i in triangles.indices {
                let t = triangles[i]
                if Double(t.maxX) >= minX && Double(t.minX) <= maxX && Double(t.maxZ) >= minZ && Double(t.minZ) <= maxZ {
                    candidates.append(i)
                }
            }

            let steps = 48
            var hitTime = landing, previous = first
            var hit: Int?
            var step = 1
            while !candidates.isEmpty && step <= steps && hit == nil {
                var best = 2.0
                let p = f.point(at: landing * Double(step) / Double(steps))
                let along = Vec3(p.x - previous.x, p.y - previous.y, p.z - previous.z)
                for c in candidates {
                    if let s = triangles[c].hit(from: previous, along: along), s < best {
                        best = s
                        hit = c
                    }
                }
                if hit != nil { hitTime = landing * (Double(step - 1) + best) / Double(steps) }
                previous = p
                step += 1
            }

            let stream = kind == .stream
            addRibbon(f, start: start, duration: hitTime, kind: kind, seed: seed, halfWidth: stream ? 0.013 : 0.010,
                      spreading: 0, opacity: stream ? 0.80 : 0.66)
            addRibbon(f, start: start, duration: hitTime, kind: .halo, seed: seed, halfWidth: stream ? 0.020 : 0.026,
                      spreading: stream ? 6.0 : 1.5, opacity: stream ? 0.13 : 0.08)
            let point = f.point(at: hitTime), velocity = f.velocity(at: hitTime)
            let impact = impacts.count
            impacts.append(Impact(position: point, speed: dot(velocity, velocity).squareRoot(), body: hit != nil))
            if hit == nil && hitTime == containment && point.y > filmY + 0.05 {
                // Spray off the glass, and a trickle running down it.
                impacts[impact].body = true
                impacts[impact].speed *= 0.5
                impacts[impact].normal = wall
                let trickle = Flight(origin: Vec3(point.x + 0.012 * wall.x, point.y, point.z + 0.012 * wall.z),
                                     velocity: Vec3(0, -0.6, 0))
                addRibbon(trickle, start: start + hitTime, duration: trickle.landing, kind: .drip, seed: mix32(seed &+ 3),
                          halfWidth: 0.009, spreading: 0, opacity: 0.5)
                impacts.append(Impact(position: trickle.point(at: trickle.landing),
                                      speed: (0.36 + 2 * gravity * (point.y - filmY)).squareRoot(), body: false))
                return
            }
            guard let hit else { return }

            let faceNormal = triangles[hit].normal
            var n = Vec3(Double(faceNormal.x), Double(faceNormal.y), Double(faceNormal.z))
            if dot(n, velocity) > 0 { n = Vec3(-n.x, -n.y, -n.z) }
            impacts[impact].normal = n
            if bounce >= maxBounces { return }

            let into = dot(velocity, n)
            var outward = Vec3(n.x, 0, n.z)
            var reach = (outward.x * outward.x + outward.z * outward.z).squareRoot()
            if reach < 0.08 {
                let angle = 2 * Double.pi * random01(seed, 7)
                outward.x = cos(angle)
                outward.z = sin(angle)
                reach = 1
            }
            let push = 0.25 + 0.45 * random01(seed, 8), lateral = random01(seed, 9) - 0.5
            var next = Flight(origin: .zero, velocity: .zero)
            for k in 0..<3 {
                outward[k] /= reach
                next.velocity[k] = 0.16 * (velocity[k] - into * n[k]) + push * outward[k] + 0.2 * n[k]
                next.origin[k] = point[k] + 0.03 * n[k] + 0.015 * outward[k]
            }
            next.velocity.x += 0.35 * lateral * -outward.z
            next.velocity.z += 0.35 * lateral * outward.x
            trace(next, start: start + hitTime, kind: .drip, seed: mix32(seed &+ 0x51ed27), bounce: bounce + 1)
        }
    }
}
