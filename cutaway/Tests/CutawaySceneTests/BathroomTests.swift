// Bathroom checks: its object table and pick targets, a scripted run of the shower door and
// valve, the flush, faucet and shower state, the glass order and the lights switching.

@testable import CutawayScene
internal import Foundation
import Testing

enum BathroomFixture {
    static let resources = CutawayAssets.root

    /// Loaded once: tracing the shower's streams against the figure takes a while.
    static let bathroom: Bathroom? = try? Bathroom(resources: resources)
}

struct BathroomTests {
    private func room() throws -> Bathroom { try #require(BathroomFixture.bathroom) }

    private func commands(_ b: borrowing MeshBuilder) -> [DrawCommand] { (0..<b.commands.count).map { b.commands[$0] } }

    @Test func objectTableMatchesTheReference() {
        #expect(Bathroom.id == "bathroom" && Bathroom.name == "Bathroom")
        #expect(Bathroom.Object.allCases.map(\.name) == [
            "room", "windows", "towel bar", "hanging towel", "vanity cabinet", "left cabinet door", "right cabinet door",
            "soap", "toilet paper", "basin", "faucet", "sink drain", "mirror frame", "mirror glass", "mirror light bars",
            "toilet", "toilet lid", "flush button", "shower light", "shower tray", "shower frame", "shower valve",
            "shower door handle", "shower door glass", "shower figure", "shower floor mat", "vanity floor mat",
        ])
        // RENDER_NOT_IN_ROOM_PROBE 1, NOT_IN_LOCAL_PROBE 2, OWN_BUFFERS 4, PICK_ONLY 8, DYNAMIC_MATERIAL 16.
        #expect(Bathroom.Object.allCases.map(\.flags.rawValue) == [
            0, 16, 0, 0, 0, 0, 0, 0, 0, 3, 2, 2, 0, 8, 16, 1, 1, 1, 16, 0, 0, 0, 0, 8, 7, 0, 0,
        ])
        #expect(Bathroom.Object.allCases.map(\.noShadowFrom.rawValue) == [
            0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 3, 0, 0, 0, 4, 0, 0, 0, 0, 0, 3, 0, 0,
        ])
        #expect(Bathroom.Object.allCases.map { $0.pick?.rawValue ?? 0 } == [
            0, 8, 0, 0, 0, 4, 4, 0, 0, 0, 1, 0, 7, 7, 7, 0, 3, 2, 9, 0, 0, 5, 6, 6, 0, 0, 0,
        ])
        #expect(Bathroom.Object.allCases.enumerated().filter(\.element.isMovable).map(\.offset) == [5, 6, 16, 22, 23])
        #expect(Bathroom.Target.allCases.map(\.rawValue) == Array(0...9))
        #expect(Bathroom.Target.allCases.map(\.name) == [
            "nothing", "faucet", "flush button", "toilet lid", "cabinet doors", "shower valve", "shower door",
            "mirror and light bars", "day/night window", "shower overhead light",
        ])
    }

    @Test func sceneValuesMatchTheReference() throws {
        let bathroom = try room()
        #expect(bathroom.lights.count == 4)
        #expect(within(bathroom.lights[2].position, SIMD3(4.9, 6.04, -2.5), 1e-6))
        #expect(bathroom.lights[2].frosted)
        #expect(bathroom.environment.roomMin == SIMD3(-7, -2.4, -5.125))
        #expect(bathroom.environment.roomMax == SIMD3(7, Float(-2.4 + 8.6), 5.375))
        #expect(bathroom.environment.frostedEnclosure != nil)
        #expect(bathroom.home.center == Vec3(0, -2.4 + 8.6 / 2, -5.125 + 5.25 + 3.5 / 2))
        // The mirror faces the room from the back wall, its glass in front of the frame.
        let mirror = try #require(bathroom.mirror)
        #expect(mirror.normal == Vec3(0, 0, 1))
        #expect(abs(mirror.corners[0].z - (-5.125 + 0.17)) < 1e-12)
        #expect(bathroom.doorway?.open == 0)
        #expect(bathroom.status == "Bathroom   F: flush   L: level (Resting)   G: faucet (off)   N: night")
        // The shower runs from the start; its streams and impacts were traced against the figure.
        #expect(bathroom.showerWater.flow == 1)
        #expect(!bathroom.showerWater.streams.isEmpty)
        #expect(!bathroom.showerWater.bodyImpacts.isEmpty)
    }

    /// A scripted bathroom run (F pressed at frame 0 and G at 200, the shower door clicked at
    /// frame 300 and the valve at 390, 900 frames), stepped at the app's fixed rate,
    /// drawing every 30th frame's dynamic objects and translucent layers.
    @Test func scriptedRunOpensTheDoorAndStopsTheShower() throws {
        var bathroom = try room()
        var flushedAt: Double?
        var maxDoor = 0.0
        for frame in 0...900 {
            let time = Double(frame) / 60
            if frame > 0 { _ = bathroom.update(dt: min(0.1, time - Double(frame - 1) / 60), time: time) }
            if frame == 0 || frame == 200 {
                let key: Character = frame == 0 ? "F" : "G"
                bathroom.keyDown(key, time: time)
                bathroom.keyUp(key, time: time)
            }
            bathroom.beginFrame(time: time)
            if frame % 30 == 0 {
                var b = MeshBuilder()
                for object in Bathroom.Object.allCases where object.flags.contains(.dynamicMaterial) {
                    bathroom.draw(object, into: &b)
                }
                bathroom.drawTranslucent(into: &b, view: .identity)
                #expect(b.vertices.count > 0)
            }
            if frame == 300 { do { let response = bathroom.activate(.showerDoor, time: time); #expect(response == []) } }
            if frame == 390 { do { let response = bathroom.activate(.showerValve, time: time); #expect(response == []) } }
            if bathroom.toiletWater.isFlushing, flushedAt == nil { flushedAt = time }
            maxDoor = max(maxDoor, bathroom.showerDoor.open)
            if frame == 360 { #expect(bathroom.showerDoor.open == 1) }
        }
        #expect(flushedAt == 0)
        #expect(!bathroom.toiletWater.isFlushing)
        #expect(maxDoor == 1 && bathroom.showerDoor.open == 1)
        #expect(bathroom.placement(of: .showerDoorGlass) != .identity)
        #expect(bathroom.doorway?.open == 1)
        #expect(bathroom.vanitySink.isRunning)
        #expect(!bathroom.showerWater.valveOn && bathroom.showerWater.flow == 0)
        // With the shower off, only the toilet's pool, the faucet and the glass draw.
        var b = MeshBuilder()
        bathroom.drawTranslucent(into: &b, view: .identity)
        #expect(b.particles.count == 0)
    }

    @Test func flushRunsThroughItsStages() throws {
        var water = Bathroom.ToiletWater()
        #expect(water.current.stage == .ready && water.status == "Resting")
        water.cyclePreview()
        #expect(water.status == "Mid-drain")
        water.startFlush(time: 10)
        #expect(water.preview == .resting && water.current.stage == .wash)
        var stages: [Bathroom.ToiletWater.Stage] = []
        for t in [10.5, 12.0, 14.5, 18.4, 18.6] {
            water.update(time: t)
            stages.append(water.current.stage)
        }
        #expect(stages == [.wash, .drain, .refill, .refill, .ready])
        #expect(!water.isFlushing && water.status == "Resting")
        // The level rises in the wash, falls to the low level and refills.
        #expect(water.state(at: 1.5).level == Bathroom.Toilet.bowlRimY - 1.00 + 0.07)
        #expect(water.state(at: 4.0).level == Bathroom.Toilet.bowlRimY - 1.40)
        #expect(water.state(at: 8.5).level == Bathroom.Toilet.bowlRimY - 1.00)
        // A second flush waits for the first; L is ignored during one.
        water.startFlush(time: 20)
        water.startFlush(time: 21)
        #expect(water.flushStart == 20)
        water.cyclePreview()
        #expect(water.preview == .resting)

        var bathroom = try room()
        bathroom.keyDown("f", time: 3)
        #expect(bathroom.toiletWater.flushStart == 3)
        do { let response = bathroom.activate(.flush, time: 4); #expect(response == []) }
        #expect(bathroom.toiletWater.flushStart == 3)
        _ = bathroom.update(dt: 1.0 / 60, time: 4)
        #expect(bathroom.status?.contains("level (Wash)") == true)
        // A flush draws the wash, jet and bubbles over the pool.
        var still = MeshBuilder(), flushing = MeshBuilder()
        try room().drawTranslucent(into: &still, view: .identity)
        bathroom.drawTranslucent(into: &flushing, view: .identity)
        #expect(commands(flushing).contains(.water(.film)) && !commands(still).contains(.water(.film)))
    }

    @Test func faucetKeyTogglesOncePerPress() throws {
        var bathroom = try room()
        bathroom.keyDown("g", time: 1)
        #expect(bathroom.vanitySink.isRunning)
        bathroom.keyDown("G", time: 1.1)
        #expect(bathroom.vanitySink.isRunning)
        bathroom.keyUp("G", time: 1.2)
        bathroom.keyDown("G", time: 1.3)
        #expect(!bathroom.vanitySink.isRunning)
        do { let response = bathroom.activate(.faucet, time: 2); #expect(response == []) }
        #expect(bathroom.vanitySink.isRunning)
        #expect(bathroom.status?.contains("G: faucet (on)") == true)
    }

    @Test func hingesSwingOnClicks() throws {
        var bathroom = try room()
        #expect(bathroom.lid.open == 1 && bathroom.cabinetDoors.open == 0 && bathroom.showerDoor.open == 0)
        _ = bathroom.activate(.toiletLid, time: 0)
        _ = bathroom.activate(.cabinetDoors, time: 0)
        let moved = bathroom.update(dt: 0.1, time: 0.1)
        #expect(moved)
        #expect(bathroom.lid.open < 1 && bathroom.cabinetDoors.open > 0)
        for i in 2...10 { _ = bathroom.update(dt: 0.1, time: Double(i) / 10) }
        #expect(bathroom.lid.open == 0 && bathroom.cabinetDoors.open == 1)
        let stillMoving = bathroom.update(dt: 0.1, time: 1.1)
        #expect(!stillMoving)
        // The lid closed lies on the seat; the doors swing outward about their outer edges.
        #expect(bathroom.placement(of: .toiletLid) == Bathroom.Toilet.lidTransform(open: 0))
        let left = bathroom.placement(of: .leftCabinetDoor), right = bathroom.placement(of: .rightCabinetDoor)
        #expect(left.direction(Vec3(1, 0, 0)).z > 0 && right.direction(Vec3(-1, 0, 0)).z > 0)
    }

    @Test func lightsSwitchDarkAndLit() throws {
        var bathroom = try room()
        let lit = bathroom.lights
        #expect(lit[0].diffuse != .zero && lit[1].diffuse != .zero && lit[2].diffuse != .zero)
        #expect(lit[3].diffuse == .zero)

        do { let response = bathroom.activate(.mirror, time: 0); #expect(response == .relight) }
        #expect(bathroom.lights[0] == lit[0].dark && bathroom.lights[1] == lit[1].dark && bathroom.lights[2] == lit[2])
        do { let response = bathroom.activate(.showerLight, time: 0); #expect(response == .relight) }
        #expect(bathroom.lights[2] == lit[2].dark)
        func emission(_ object: Bathroom.Object) -> [DrawCommand] {
            var b = MeshBuilder()
            bathroom.draw(object, into: &b)
            return commands(b).filter { if case .material = $0 { true } else { false } }
        }
        #expect(emission(.mirrorLightBars).allSatisfy { $0 == .material(.emission(lampAmbient)) })
        #expect(emission(.showerLight).allSatisfy { $0 == .material(.emission(lampAmbient)) })
        _ = bathroom.activate(.mirror, time: 0)
        _ = bathroom.activate(.showerLight, time: 0)
        #expect(bathroom.lights == lit)
        #expect(emission(.showerLight).first == .material(.emission(SIMD4(10.2, 10.8, 11.7, 1))))

        do { let response = bathroom.activate(.window, time: 0); #expect(response == .toggleDaylight) }
        bathroom.setDaylight(true)
        #expect(bathroom.lights[3].diffuse.x > 0)
        #expect(within(bathroom.lights[3].inward, SIMD3(-1, 0, 0), 1e-6))
        #expect(bathroom.backdrop == WindowFixture.backdrop(daylight: true))
        #expect(bathroom.environment.openReflectionColor == WindowFixture.openReflectionColor(daylight: true))
        #expect(bathroom.status?.hasSuffix("N: day") == true)
    }

    @Test func glassDrawsBackToFront() {
        typealias Shower = Bathroom.Shower
        // From the front-left (the home view): the side panel, then the fixed front, then the
        // door in a layer of its own once it opens.
        #expect(Shower.glassLayers(viewDirection: SIMD2(-0.5, 0.8), doorOpen: 0) == [[.side, .fixedFront, .door]])
        #expect(Shower.glassLayers(viewDirection: SIMD2(-0.5, 0.8), doorOpen: 0.5) == [[.side, .fixedFront], [.door]])
        // From the front-right the fixed panes overlap.
        #expect(Shower.glassLayers(viewDirection: SIMD2(0.5, 0.8), doorOpen: 0) == [[.side], [.fixedFront, .door]])
        // From behind, the door first.
        #expect(Shower.glassLayers(viewDirection: SIMD2(0.5, -0.8), doorOpen: 1) == [[.door], [.fixedFront, .side]])
    }
}
