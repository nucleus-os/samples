// Kitchen checks: its object table and pick targets, the scripted
// faucet run, the sink doors and day/night switching.

@testable import CutawayScene
import Testing

@Suite struct KitchenTests {
    @Test func objectTableMatchesTheReference() {
        #expect(Kitchen.id == "kitchen" && Kitchen.name == "Kitchen")
        #expect(Kitchen.Object.allCases.map(\.name) == [
            "shell", "window", "wall cabinets", "tile backsplash", "storage and island", "sink mat", "sink cabinet",
            "countertop", "sink basin", "faucet", "left sink door", "right sink door",
        ])
        #expect(Kitchen.Object.allCases.map(\.flags.rawValue) == [0, 1 << 4, 0, 0, 0, 0, 0, 0, 0, 1 << 1, 0, 0])
        #expect(Kitchen.Object.allCases.allSatisfy { $0.noShadowFrom.isEmpty })
        #expect(Kitchen.Object.allCases.map { $0.pick?.rawValue ?? 0 } == [0, 3, 0, 0, 0, 0, 0, 0, 0, 1, 2, 2])
        #expect(Kitchen.Object.allCases.map(\.isMovable) == Array(repeating: false, count: 10) + [true, true])
        #expect(Kitchen.Target.allCases.map(\.rawValue) == [0, 1, 2, 3])
        #expect(Kitchen.Target.allCases.map(\.name) == ["nothing", "faucet", "sink cabinet doors", "day/night window"])
    }

    @Test func sceneValuesMatchTheReference() {
        let kitchen = Kitchen()
        #expect(kitchen.lights.count == 2)
        #expect(kitchen.lights[0].position == SIMD3(1.4, Float(8.6 - 0.86), 0.61))
        #expect(kitchen.environment.roomMin == SIMD3(-7, 0, -5.25))
        #expect(kitchen.environment.roomMax == SIMD3(7, 8.6, 5.25))
        // Above the basin: the sink unit stands at the back wall under the window.
        #expect(within(kitchen.environment.localProbeCenter, SIMD3(0, 3.6, -4.15), 1e-6))
        #expect(kitchen.home == CameraHome(azimuth: 35, elevation: 35, zoom: 1, center: Vec3(0, 3.1, 0)))
        #expect(kitchen.mirror == nil && kitchen.doorway == nil)
        #expect(kitchen.status == "Kitchen   G: faucet (off)   N: night")
    }

    @Test func daylightSwitchesTheWindowLight() {
        var kitchen = Kitchen()
        #expect(kitchen.lights[1].diffuse == .zero)
        #expect(kitchen.backdrop == WindowFixture.backdrop(daylight: false))
        kitchen.setDaylight(true)
        #expect(kitchen.lights[1].diffuse.x > 0)
        #expect(kitchen.lights[1].inward == SIMD3(0, 0, 1))
        #expect(kitchen.lights[1].position == SIMD3(0, 5.65, -5.0))
        #expect(kitchen.backdrop == WindowFixture.backdrop(daylight: true))
        #expect(kitchen.environment.openReflectionColor == WindowFixture.openReflectionColor(daylight: true))
        #expect(kitchen.status == "Kitchen   G: faucet (off)   N: day")
        // The overhead light doesn't change.
        #expect(kitchen.lights[0] == Kitchen().lights[0])

        // The window is a dynamic-material object: its sky follows the daylight.
        func skyEmission(_ kitchen: Kitchen) -> DrawCommand {
            var b = MeshBuilder()
            kitchen.draw(.window, into: &b)
            return b.commands[1]
        }
        #expect(skyEmission(kitchen) == .material(.emission(SIMD4(58.0, 58.0, 56.5, 1))))
        kitchen.setDaylight(false)
        #expect(skyEmission(kitchen) == .material(.emission(lampAmbient)))
        #expect(kitchen.activate(.window, time: 0) == .toggleDaylight)
    }

    /// A scripted kitchen run: G pressed at frame 0, then 300 frames at 1/60 s.
    @Test func scriptedFaucetRunFillsTheBasin() {
        var kitchen = Kitchen()
        var frame = 0
        func time(_ frame: Int) -> Double { Double(frame) / 60 }
        kitchen.keyDown("G", time: time(0))
        kitchen.keyUp("G", time: time(0))
        kitchen.beginFrame(time: time(0))
        #expect(kitchen.status == "Kitchen   G: faucet (on)   N: night")
        while frame < 300 {
            frame += 1
            let moved = kitchen.update(dt: min(0.1, time(frame) - time(frame - 1)), time: time(frame))
            #expect(!moved)
            kitchen.beginFrame(time: time(frame))
        }
        #expect(kitchen.status == "Kitchen   G: faucet (on)   N: night")

        var b = MeshBuilder()
        kitchen.drawTranslucent(into: &b, view: .identity)
        var pools: [Double] = [], streams = 0
        for i in 0..<b.commands.count {
            switch b.commands[i] {
            case .pool(.sinkPool, let level, let footprint):
                pools.append(level)
                #expect(footprint.squareness == 8 && footprint.radiusX == 0.72)
            case .water(.stream): streams += 1
            default: break
            }
        }
        // Full after five seconds of running: the empty level plus the whole rise, above the
        // basin floor at the counter's top minus its depth.
        #expect(pools.count == 1 && streams == 1)
        #expect(abs(pools[0] - (3.0 - 0.70 + 0.007 + 0.084)) < 1e-9)
        #expect(b.attributes == VertexAttributes())

        // A held key toggles once; release re-arms it.
        kitchen.keyDown("g", time: 5)
        kitchen.keyDown("g", time: 5.1)
        #expect(kitchen.status == "Kitchen   G: faucet (off)   N: night")
        kitchen.keyUp("g", time: 5.2)
        _ = kitchen.activate(.faucet, time: 5.3)
        #expect(kitchen.status == "Kitchen   G: faucet (on)   N: night")
    }

    @Test func sinkDoorsSwingOutTogether() {
        var kitchen = Kitchen()
        let shut = kitchen.placement(of: .leftSinkDoor)
        #expect(kitchen.activate(.sinkDoors, time: 0) == [])
        var moved = 0
        while kitchen.update(dt: 1 / 60.0, time: 0) { moved += 1 }
        #expect((27...28).contains(moved))
        let left = kitchen.placement(of: .leftSinkDoor), right = kitchen.placement(of: .rightSinkDoor)
        #expect(left != shut)
        // Hinged at opposite edges, they turn opposite ways by the full swing.
        let leftFront = left.direction(Vec3(0, 0, 1)), rightFront = right.direction(Vec3(0, 0, 1))
        #expect(abs(leftFront.x + sinDegrees(100)) < 1e-6 && abs(rightFront.x - sinDegrees(100)) < 1e-6)
        #expect(kitchen.placement(of: .countertop) == .identity)
    }

    @Test func everyObjectDraws() {
        let kitchen = Kitchen()
        for object in Kitchen.Object.allCases {
            var b = MeshBuilder()
            kitchen.draw(object, into: &b)
            #expect(b.vertices.count > 0, "\(object.name) draws nothing")
            // Positions stay inside the room's box, with its walls and slab around it.
            for i in 0..<b.vertices.count {
                let p = SIMD3<Double>(b.vertices[i].position)
                #expect(p.x > -7.01 && p.x < 7.26 && p.y > -0.36 && p.y < 8.61 && p.z > -5.51 && p.z < 5.26,
                        "\(object.name) vertex \(i) at \(p)")
            }
        }

        // The countertop is one quad batch: five pieces top and bottom, six edges.
        var b = MeshBuilder()
        kitchen.draw(.countertop, into: &b)
        #expect(b.primitives.count == 1 && b.vertices.count == (5 * 2 + 6) * 4)
        #expect(b.commands[0] == .surfaceMaterial(.marble))
        #expect(b.commands[1] == .capability(.texture2D, enabled: true))
        #expect(b.commands[2] == .texture("resources/textures/vanity-marble.bmp"))
    }
}
