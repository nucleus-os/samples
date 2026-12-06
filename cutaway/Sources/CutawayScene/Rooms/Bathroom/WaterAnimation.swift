// The toilet's water (rooms/bathroom/water_anim.c): the bowl's pool, and a flush's rim wash,
// inlet jet, impact bubbles, drain dimple and refill. A flush runs on the scene clock from the
// moment it starts; between flushes the level can be previewed at three heights.

#if canImport(Darwin)
internal import Darwin
#else
internal import Glibc
#endif

extension Bathroom {
    struct ToiletWater: Sendable {
        static let ringCount = 24
        static let washSeconds = 1.5
        static let drainSeconds = 2.5
        static let refillSeconds = 4.5
        static let drainStart = washSeconds
        static let refillStart = drainStart + drainSeconds
        static let duration = refillStart + refillSeconds
        static let jetRun = 0.24
        static let rimWashDuration = 2.25
        static let wallFlowSpeed = 1.55
        static let wallTurnPerDepth = 136.0
        static let poolTurnRate = 178.0

        // Water levels, measured down from the bowl rim.
        static let restingDepth = 1.00
        static let midDrainDepth = 1.19
        static let lowDepth = 1.40
        static let washLevelRise = 0.07
        static let refillTurbulence = 0.35

        enum Stage: Sendable {
            case ready, wash, drain, refill

            var label: String {
                switch self {
                case .ready: "Ready"
                case .wash: "Wash"
                case .drain: "Drain"
                case .refill: "Refill"
                }
            }
        }

        /// The resting level between flushes, which L cycles through.
        enum Preview: Int, CaseIterable, Sendable {
            case resting, midDrain, low

            var label: String {
                switch self {
                case .resting: "Resting"
                case .midDrain: "Mid-drain"
                case .low: "Low"
                }
            }
        }

        /// The water at a moment of a flush.
        struct State: Sendable {
            var time, level, rippleStrength: Double
            var stage: Stage
        }

        private(set) var preview = Preview.resting
        /// When the running flush started, on the scene clock.
        private(set) var flushStart: Double?
        /// How far into the running flush the last update was.
        private(set) var flushTime: Double?

        var isFlushing: Bool { flushStart != nil }

        /// The water `t` seconds into a flush; outside one (`t` < 0 or past its end), at rest at
        /// the previewed level.
        func state(at t: Double) -> State {
            let rim = Toilet.bowlRimY
            let restingLevel = rim - Self.restingDepth
            let lowLevel = rim - Self.lowDepth
            var w = State(time: t, level: restingLevel, rippleStrength: 0, stage: .ready)
            if t < 0 || t >= Self.duration {
                switch preview {
                case .resting: break
                case .midDrain: w.level = rim - Self.midDrainDepth
                case .low: w.level = lowLevel
                }
                return w
            }
            if t < Self.drainStart {
                let a = smoothstep(t / Self.washSeconds)
                w.level += Self.washLevelRise * a
                w.rippleStrength = a
                w.stage = .wash
            } else if t < Self.refillStart {
                let a = smoothstep((t - Self.drainStart) / Self.drainSeconds)
                w.level = (restingLevel + Self.washLevelRise) * (1 - a) + lowLevel * a
                w.rippleStrength = 1 - (1 - Self.refillTurbulence) * a
                w.stage = .drain
            } else {
                let a = smoothstep((t - Self.refillStart) / Self.refillSeconds)
                w.level = lowLevel + (restingLevel - lowLevel) * a
                w.rippleStrength = Self.refillTurbulence * (1 - a)
                w.stage = .refill
            }
            return w
        }

        /// The water as it draws now.
        var current: State { state(at: flushTime ?? -1) }

        /// The HUD's word for the bowl.
        var status: String {
            let water = current
            return water.stage == .ready ? preview.label : water.stage.label
        }

        /// Starts a flush at `time`, unless one is running.
        mutating func startFlush(time: Double) {
            if flushStart != nil { return }
            preview = .resting
            flushStart = time
            flushTime = 0
        }

        /// Steps the resting level, between flushes.
        mutating func cyclePreview() {
            if flushStart == nil {
                preview = Preview(rawValue: (preview.rawValue + 1) % Preview.allCases.count) ?? .resting
            }
        }

        /// The room's update at scene time `time`. Returns whether a flush is running.
        @discardableResult
        mutating func update(time: Double) -> Bool {
            guard let start = flushStart else { return false }
            let elapsed = time - start
            if elapsed < Self.duration {
                flushTime = elapsed
                return true
            }
            flushStart = nil
            flushTime = nil
            return false
        }

        // MARK: Motion

        private static func washAngle(depth: Double) -> Double {
            Layout.rimInletAngle + wallTurnPerDepth * (depth - Layout.rimInletDepth)
        }

        private static func drainStrength(_ time: Double) -> Double {
            smoothstep((time - drainStart) / 0.42) * (1 - smoothstep((time - (refillStart - 0.35)) / 0.50))
        }

        /// Continuous angular travel that slows as the refill replaces the flush current.
        private static func poolTurn(_ time: Double) -> Double {
            let refillAge = fmax(0, time - refillStart)
            let coastTime = 0.40
            return poolTurnRate * (fmin(time, refillStart) + coastTime * (1 - exp(-refillAge / coastTime)))
        }

        private static func poolHeight(_ water: State, _ section: Toilet.BowlSection, x: Double, z: Double) -> Double {
            if water.stage == .ready { return water.level }

            let u = x / section.radiusX, v = (z - section.centerZ) / section.radiusZ
            let radius = (u * u + v * v).squareRoot()
            let edge = 1 - smoothstep((radius - 0.84) / 0.16)
            if edge <= 0 { return water.level }
            let angle = atan2(v, u)
            let rotation = poolTurn(water.time) * (3.141592653589793 / 180)
            let azimuth = angle - rotation
            let spiral = 0.007 * water.rippleStrength * smoothstep(radius / 0.28)
                * (sin(3 * azimuth - 8 * radius) + 0.34 * sin(2 * azimuth - 4 * radius))
            let sinkRadius = hypot(x, z - Toilet.outletCenterZ) / (0.42 * section.radiusX)
            let dimple = 0.045 * drainStrength(water.time) * exp(-sinkRadius * sinkRadius)
            let inletDistance = hypot(x + 0.40 * section.radiusX, z - section.centerZ + 0.45 * section.radiusZ)
            let refillWave = 0.008 * water.rippleStrength * sin(50 * inletDistance - 13 * water.time)
            let refill = smoothstep((water.time - refillStart) / 0.65)
            let depth = Toilet.bowlRimY - water.level
            let hitAngle = washAngle(depth: depth)
            let hitX = 0.88 * section.radiusX * cosDegrees(hitAngle)
            let hitZ = section.centerZ + 0.88 * section.radiusZ * sinDegrees(hitAngle)
            let distance = hypot(x - hitX, z - hitZ)
            let sinceImpact = water.time - (depth - Layout.rimInletDepth) / wallFlowSpeed
            let impact = smoothstep(sinceImpact / 0.14) * (1 - smoothstep((sinceImpact - rimWashDuration) / 0.45))
            let pulse = 0.007 * impact * exp(-5 * distance) * sin(48 * distance - 19 * sinceImpact)
            let swirl = (1 - refill) * spiral + refill * refillWave
            return water.level + edge * (swirl - dimple + pulse)
        }

        // MARK: Drawing

        /// The pool, and during a flush the wash, jet and bubbles (`waterDraw`).
        func draw(into b: inout MeshBuilder) {
            let water = current
            let section = Toilet.section(atDepth: Toilet.bowlRimY - water.level)
            b.withSavedTransform { b in
                Toilet.position(&b)
                Self.drawPool(&b, water, section)
                if water.stage != .ready {
                    // glPushAttrib(… GL_CURRENT_BIT) … glPopAttrib: the colours and normals set
                    // here don't outlast it.
                    b.withSavedAttributes { b in
                        b.blendOver()
                        b.depthMask(false)
                        b.enable(.cullFace)
                        b.cullBackFaces()
                        b.beginWater(.film)
                        Self.drawRimWash(&b, water)
                        Self.drawRimJet(&b, time: water.time)
                        b.endWater()

                        b.disable(.cullFace)
                        b.disable(.lighting)
                        drawImpactBubbles(&b, water, section)
                    }
                }
            }
        }

        private static func footprint(_ section: Toilet.BowlSection) -> WaterFootprint {
            WaterFootprint(centerX: 0, centerZ: section.centerZ, radiusX: section.radiusX, radiusZ: section.radiusZ,
                           squareness: 0, yawDegrees: 0)
        }

        /// The pool is opaque: its shader shows the bowl through it by refraction. It writes
        /// depth, so the flush water drawn after it stays in front of it or behind it.
        private static func drawPool(_ b: inout MeshBuilder, _ water: State, _ section: Toilet.BowlSection) {
            let rise = 0.016
            let surface = footprint(section)
            let mesh = WaterPoolMesh(
                surface: surface, contact: footprint(Toilet.section(atDepth: Toilet.bowlRimY - water.level - rise)),
                meniscusHeight: rise, opacity: 1, normalStep: 0.008, rings: ringCount, edgeRings: 8, angleStep: angleStep)
            b.disable(.blend)
            b.depthMask(true)
            b.beginPool(.pool, level: water.level, footprint: surface)
            b.waterPool(mesh) { x, z in poolHeight(water, section, x: x, z: z) }
            b.endWater()
        }

        /// The outlet feeds a short raised stream before the water spreads over the wall.
        private static func rimJetPoint(_ u: Double) -> Vec3 {
            let depth = Layout.rimInletDepth + jetRun * u
            let section = Toilet.section(atDepth: depth)
            let angle = washAngle(depth: depth) - 10 * sinDegrees(180 * u)
            let lift = 0.012 + 0.082 * sinDegrees(180 * u)
            let overlap = 1 - smoothstep(u / 0.24)
            let normal = Toilet.loftNormal(section, angle: angle)
            return Toilet.surfacePoint(section, depth: depth, angle: angle, normal: normal,
                                       offset: lift + overlap * Toilet.rimPortOffset(Toilet.rimPortRadius(depth: depth, angle: angle)))
        }

        private static func rimJetRing(_ b: inout MeshBuilder, u: Double, time: Double, angle: Int) {
            let center = rimJetPoint(u)
            let tangent = normalize(rimJetPoint(u + 0.001) - center)
            let axisLength = hypot(tangent.y, tangent.z)
            let across = Vec3(0, tangent.z / axisLength, -tangent.y / axisLength)
            let normal = across * cosDegrees(Double(angle)) + cross(tangent, across) * sinDegrees(Double(angle))
            let radius = (0.070 - 0.035 * u) * (1 + 0.08 * sin(16 * u - 31 * time))
            b.normal(normal)
            b.texCoord(0, 0.92 * (1 - smoothstep((u - 0.78) / 0.22)))
            b.vertex(center + normal * radius)
        }

        private static func drawRimJet(_ b: inout MeshBuilder, time: Double) {
            let segments = 18
            let travel = jetRun / wallFlowSpeed
            let start = fmax(0, (time - rimWashDuration) / travel)
            let end = fmin(1, time / travel)
            if end <= start { return }
            for segment in 0..<segments {
                let u0 = start + (end - start) * Double(segment) / Double(segments)
                let u1 = start + (end - start) * Double(segment + 1) / Double(segments)
                b.primitive(.quadStrip) { b in
                    for angle in stride(from: 0, through: fullTurn, by: 24) {
                        rimJetRing(&b, u: u1, time: time, angle: angle)
                        rimJetRing(&b, u: u0, time: time, angle: angle)
                    }
                }
            }
        }

        /// Uneven wet bands carry the same flow down the loft to the waterline.
        private static func rimWetCoverage(depth: Double, angle: Double, time: Double) -> Double {
            let fromInlet = depth - Layout.rimInletDepth
            let turn = angle - washAngle(depth: depth)
            let edgeVariation = 0.030 * sinDegrees(5 * turn + 150 * depth) + 0.017 * sinDegrees(11 * turn - 200 * depth)
            let age = time - fromInlet / wallFlowSpeed
            let pulse = smoothstep((age - edgeVariation) / 0.13) * (1 - smoothstep((age - rimWashDuration) / 0.20))
            let width = 13 + 34 * smoothstep(fromInlet)
            let coverage = smoothstep((cosDegrees(turn) - cosDegrees(width)) / (1 - cosDegrees(width)))
            let breakup = 0.59 + 0.25 * sinDegrees(10 * turn + 81 * age + 45 * depth) + 0.16 * sinDegrees(19 * turn - 102 * age)
            let merge = smoothstep((fromInlet - 0.04) / 0.25)
            return pulse * merge * coverage * (0.40 + 0.55 * breakup)
        }

        private static func rimWashVertex(_ b: inout MeshBuilder, _ section: Toilet.BowlSection, depth: Double, angle: Int,
                                          time: Double) {
            let c = cosDegrees(Double(angle)), s = sinDegrees(Double(angle))
            let wet = rimWetCoverage(depth: depth, angle: Double(angle), time: time)
            let lift = 0.007 + 0.020 * wet
            let normal = Toilet.loftNormal(section, angle: Double(angle))
            let point = Toilet.surfacePoint(section, depth: depth, angle: Double(angle), normal: normal, offset: lift)

            // The slope of the water film changes the reflection independently of the porcelain.
            let sideX = -section.radiusX * s, sideZ = section.radiusZ * c
            let downX = section.slopeX * c, downZ = section.slopeCenter + section.slopeZ * s
            let sideLength = hypot(sideX, sideZ)
            let side = (rimWetCoverage(depth: depth, angle: Double(angle + 2), time: time) - wet) * 0.020
                / (0.034906585 * sideLength * sideLength)
            let down = (rimWetCoverage(depth: depth + 0.012, angle: Double(angle), time: time) - wet) * 0.020
                / (0.012 * (1 + downX * downX + downZ * downZ))
            b.normal(normal.x - side * sideX - down * downX, normal.y + down, normal.z - side * sideZ - down * downZ)
            b.texCoord(0, wet)
            b.vertex(point)
        }

        private static func drawRimWash(_ b: inout MeshBuilder, _ water: State) {
            let rings = 48
            let start = Layout.rimInletDepth + fmax(0, (water.time - rimWashDuration - 0.20) * wallFlowSpeed)
            let end = fmin(Toilet.bowlRimY - water.level, Layout.rimInletDepth + (water.time + 0.05) * wallFlowSpeed)
            if end <= start { return }

            var upper = Toilet.section(atDepth: start)
            for ring in 0..<rings {
                let top = start + (end - start) * Double(ring) / Double(rings)
                let bottom = start + (end - start) * Double(ring + 1) / Double(rings)
                let lower = Toilet.section(atDepth: bottom)
                b.primitive(.quadStrip) { b in
                    for angle in stride(from: 0, through: fullTurn, by: angleStep) {
                        rimWashVertex(&b, upper, depth: top, angle: angle, time: water.time)
                        rimWashVertex(&b, lower, depth: bottom, angle: angle, time: water.time)
                    }
                }
                upper = lower
            }
        }

        /// A parcel reaches the current waterline, then joins the rotating pool.
        private func washImpactTime(emitted: Double) -> Double {
            var impact = emitted + (Self.restingDepth - Layout.rimInletDepth) / Self.wallFlowSpeed
            for _ in 0..<4 {
                impact = emitted + (Toilet.bowlRimY - state(at: impact).level - Layout.rimInletDepth) / Self.wallFlowSpeed
            }
            return impact
        }

        /// A partial specular arc leaves the porcelain visible through the bubble.
        private static func drawBubbleGlint(_ b: inout MeshBuilder, _ water: State, _ section: Toilet.BowlSection, x: Double,
                                            z: Double, radius: Double, angle: Double, alpha: Double) {
            b.primitive(.quadStrip) { b in
                for step in 0...10 {
                    let fraction = Double(step) / 10.0
                    let arc = angle + 155 * fraction
                    let fade = alpha * sinDegrees(180 * fraction)
                    for edge in 0..<2 {
                        let r = radius * (edge != 0 ? 1 : 0.68)
                        let px = x + r * cosDegrees(arc), pz = z + 0.75 * r * sinDegrees(arc)
                        b.color(0.95, 0.97, 0.97, fade * (edge != 0 ? 0.50 : 0.86))
                        b.vertex(px, poolHeight(water, section, x: px, z: pz) + 0.006, pz)
                    }
                }
            }
        }

        private func drawImpactBubbles(_ b: inout MeshBuilder, _ water: State, _ section: Toilet.BowlSection) {
            let groups = 12
            let turn = Self.poolTurn(water.time)
            let drain = Self.drainStrength(water.time)
            for group in 0..<groups {
                let g = Double(group)
                let emitted = Self.rimWashDuration * (g + 0.17 * sinDegrees(109 * g)) / Double(groups)
                let arrival = washImpactTime(emitted: emitted)
                let age = water.time - arrival
                let lifetime = 0.23 + 0.23 * (0.5 + 0.5 * cosDegrees(89 * g))
                if age <= 0 || age >= lifetime { continue }

                let inlet = Self.washAngle(depth: Toilet.bowlRimY - state(at: arrival).level)
                let angle = inlet + turn - Self.poolTurn(arrival) + 9 * sinDegrees(113 * g)
                let drift = 0.87 * exp(-(0.40 + 0.68 * drain) * age)
                let fade = smoothstep(age / 0.055) * (1 - smoothstep((age - 0.40 * lifetime) / (0.60 * lifetime)))
                for bubble in 0..<2 {
                    let direction = angle + (bubble != 0 ? 6 : -3)
                    let r = drift - 0.043 * Double(bubble)
                    let x = section.radiusX * r * cosDegrees(direction)
                    let z = section.centerZ + section.radiusZ * r * sinDegrees(direction)
                    let size = (0.012 + 0.013 * (0.5 + 0.5 * cosDegrees(123 * g + 137 * Double(bubble))))
                        * fmin(1, section.radiusX / 0.46)
                    Self.drawBubbleGlint(&b, water, section, x: x, z: z, radius: size, angle: 120 + 44 * sinDegrees(73 * g),
                                         alpha: 0.75 * fade)
                }
            }
        }
    }
}
