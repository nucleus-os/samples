// Fixture and sauna checks: easing, frames, object tables, particle
// counts and the command shapes the fixtures emit.

@testable import CutawayScene
import Testing

@Suite struct FixtureTests {
    @Test func hingeSwingsFullyInItsSwingTime() {
        var hinge = Hinge()
        let movedWhileShut = hinge.update(dt: 1 / 60.0)
        #expect(!movedWhileShut)
        hinge.toggle()
        #expect(hinge.goal == 1)
        var elapsed = 0.0
        while hinge.update(dt: 1 / 60.0) { elapsed += 1 / 60.0 }
        #expect(hinge.open == 1)
        #expect(abs(elapsed - Hinge.swingSeconds) <= 1 / 60.0)

        // Toggling mid-swing turns it back from where it is.
        hinge.toggle()
        let closing = hinge.update(dt: 0.15)
        #expect(closing && abs(hinge.open - 2.0 / 3) < 1e-12)
        hinge.toggle()
        let opening = hinge.update(dt: 0.15)
        #expect(opening && hinge.open == 1)
        #expect(Hinge(isOpen: true).open == 1)
    }

    @Test func mountFramesAreRightHandedOrthonormal() {
        let frames = Sauna.BenchTier.allCases.map(\.stripMount) + [
            MountFrame(parent: Placement(Vec3(1, 2, 3), yawDegrees: 37), origin: Vec3(0.5, 1, -2),
                       along: Vec3(1, 0.2, 0), outward: Vec3(0, 0, 1)),
        ]
        for frame in frames {
            for axis in [frame.along, frame.across, frame.outward] { #expect(abs(length(axis) - 1) < 1e-12) }
            #expect(abs(dot(frame.along, frame.across)) < 1e-12)
            #expect(abs(dot(frame.along, frame.outward)) < 1e-12)
            #expect(abs(dot(frame.across, frame.outward)) < 1e-12)
            #expect(length(cross(frame.along, frame.across) - frame.outward) < 1e-12)
        }
    }

    @Test func saunaObjectTableMatchesTheReference() {
        #expect(Sauna.Object.allCases.map(\.name) == ["shell", "tiered benches", "lower bench strip",
                                                      "upper bench strip"])
        #expect(Sauna.Object.allCases.map(\.noShadowFrom.rawValue) == [0, 0, 1 << 1, 1 << 2])
        #expect(Sauna.Object.allCases.allSatisfy { $0.flags.isEmpty && $0.pick == nil && !$0.isMovable })
        #expect(Sauna.id == "sauna")
        let sauna = Sauna()
        #expect(sauna.lights.count == 3)
        #expect(sauna.environment.roomMin == SIMD3(-7, 0, -5.25))
        #expect(sauna.environment.roomMax == SIMD3(7, 8.6, 5.25))
    }

    @Test func saunaSteamIs36PuffsOfFourCorners() {
        var sauna = Sauna()
        sauna.beginFrame(time: 10)
        let steam = sauna.steam()
        #expect(steam.items.count == 36 * 4)
        for puff in 0..<36 {
            let first = steam.items[puff * 4]
            for corner in 1..<4 { #expect(steam.items[puff * 4 + corner].position == first.position) }
            #expect(first.position.x > -7 && first.position.x < 7)
            #expect(first.position.y > 0 && first.position.y < 8.6)
        }

        var b = MeshBuilder()
        sauna.drawTranslucent(into: &b, view: .identity)
        #expect(b.particles.count == 144)
        #expect(b.commands.count == 3)
        #expect(b.commands[0] == .steam(time: 10, opacity: 1))
        #expect(b.commands[1] == .particles(0..<144))
        #expect(b.commands[2] == .layerEnd)
    }

    @Test func saunaShellBindsPlanksOnItsInsideFaces() {
        var b = MeshBuilder()
        Sauna().draw(.shell, into: &b)
        // A floor slab and two walls, six faces each.
        #expect(b.primitives.count == 18)
        #expect(b.vertices.count == 72)
        var textures: [TextureName?] = []
        for i in 0..<b.commands.count {
            if case .texture(let name) = b.commands[i] { textures.append(name) }
        }
        #expect(textures == Array(repeating: TextureName("resources/textures/sauna-planks.bmp"), count: 3))
        // The first face is the floor's top, mapped from the far corner.
        #expect(b.vertices[0].normal == SIMD3(0, 1, 0))
        #expect(b.vertices[0].color == SIMD4(0.75, 0.74, 0.70, 1))
    }

    @Test func cabinetDoorSwingsAwayFromItsHinge() {
        let cabinet = Cabinet(placement: Placement(Vec3(1, 0, 2), yawDegrees: 90), width: 3.2, height: 2.76,
                              depth: 2.0, plinthHeight: 0.3, texture: "oak.bmp", textureRepeat: 3.2)
        let left = cabinet.door(.left, open: 0.5), right = cabinet.door(.right, open: 0.5)
        #expect(left.placement.yawDegrees == 90 - 50)
        #expect(right.placement.yawDegrees == 90 + 50)
        #expect(left.width == right.width)
        #expect(left.hinge.position.y == 0.3 + Cabinet.panel)
    }

    @Test func footprintRadiusIsOneOnItsOutline() {
        for squareness in [2.0, 8.0] {
            let footprint = WaterFootprint(centerX: 0.4, centerZ: -1, radiusX: 0.8, radiusZ: 0.5,
                                           squareness: squareness, yawDegrees: 30)
            for angle in stride(from: 0, to: 360, by: 15) {
                let (point, _) = WaterFootprint.outline(squareness: squareness, angle: angle)
                let local = Placement(Vec3(0.4, 0, -1), yawDegrees: 30)
                    .point(Vec3(point.x * 0.8, 0, point.y * 0.5))
                #expect(abs(footprint.radius(x: local.x, z: local.z) - 1) < 1e-6)
            }
        }
    }

    @Test func sinkWaterRunsFillsAndDrains() {
        struct Bowl: BasinShape {
            func surfaceY(x: Double, z: Double) -> Double { -0.4 }
            func footprint(level: Double) -> WaterFootprint {
                WaterFootprint(centerX: 0, centerZ: 0, radiusX: 0.6, radiusZ: 0.4, squareness: 2, yawDegrees: 0)
            }
        }
        var sink = SinkWater(basin: SinkBasin(placement: Placement(Vec3(0, 3, 0)), outlet: Vec3(0, 3.8, 0),
                                              shape: Bowl(), emptyLevel: -0.39, fillRise: 0.08))
        #expect(!sink.isRunning)
        sink.toggle(time: 1)
        #expect(sink.isRunning)
        sink.beginFrame(time: 3)
        var b = MeshBuilder()
        sink.draw(into: &b)
        // The pool, then the stream: 24 strips per pulse.
        var pools = 0, streams = 0
        for i in 0..<b.commands.count {
            switch b.commands[i] {
            case .pool(.sinkPool, _, _): pools += 1
            case .water(.stream): streams += 1
            default: break
            }
        }
        #expect(pools == 1 && streams == 1)
        // Attributes come back after the layer.
        #expect(b.attributes == VertexAttributes())

        sink.toggle(time: 4)
        #expect(!sink.isRunning)
        let drainingAt5 = sink.update(time: 5)
        let drainingAt10 = sink.update(time: 10)
        #expect(drainingAt5 && !drainingAt10)
        #expect(!sink.hasWater)
    }

    @Test func figureLoadsIndexedTrianglesAndKeepsTheCurrentNormal() throws {
        let obj = """
            # a quad
            v 0 0 0
            v 1 0 0
            v 1 1 0
            v 0 1 0
            vn 0 0 1
            vn 0 0 1
            vn 0 0 1
            vn 0 0 1
            f 1//1 2//2 3//3
            f 1//1 3//3 4//4
            """
        let model = try FigureModel(obj: obj)
        #expect(model.vertices.count == 4)
        #expect(model.indices == [0, 1, 2, 0, 2, 3])
        #expect(throws: FigureModel.LoadError.badFace(line: "f 1//2 2//2 3//3")) {
            try FigureModel(obj: "v 0 0 0\nvn 0 0 1\nf 1//2 2//2 3//3")
        }

        var b = MeshBuilder()
        b.normal(1, 0, 0)
        b.figure(model)
        #expect(b.vertices.count == 6)
        #expect(b.vertices[0].normal == SIMD3(0, 0, 1))
        #expect(b.attributes.normal == SIMD3(1, 0, 0))
    }

    @Test func splashSphereIsOneQuadric() {
        var b = MeshBuilder()
        b.sphere(radius: 0.011, slices: 8, stacks: 5)
        // Two pole fans and three bands.
        #expect(b.primitives.count == 5)
        #expect(b.commands.count == 1)
        for i in 0..<b.vertices.count {
            let v = b.vertices[i]
            let radius: Float = (v.position * v.position).sum().squareRoot()
            let offset: SIMD3<Float> = v.position / 0.011 - v.normal
            #expect(abs(radius - 0.011) < 1e-6)
            #expect((offset * offset).sum() < 1e-6)
        }
    }

    @Test func windowIsDarkAtNight() {
        let window = WindowFixture(placement: Placement(Vec3(7, 2.75, 0), yawDegrees: -90), width: 3.10,
                                   height: 2.28)
        #expect(window.light(daylight: false).diffuse == .zero)
        #expect(window.light(daylight: true).diffuse.x > 0)
        #expect(abs(window.light(daylight: true).inward.x + 1) < 1e-6)
    }
}
