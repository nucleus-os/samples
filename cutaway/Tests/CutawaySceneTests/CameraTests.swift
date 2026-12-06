// The orbit camera against values derived by hand from camera.c, and the mirror pass's view
// math (render.c) against its geometric meaning.

@testable import CutawayScene
internal import Foundation
internal import Testing

/// A room's home as its Room definition gives it (rooms/*/*.c), and its box (RoomLayout).
struct HomeCase: Sendable, CustomTestStringConvertible {
    var room: String
    var center: Vec3
    var roomMin, roomMax: SIMD3<Float>
    var testDescription: String { room }

    /// Every room: azimuth 35, elevation 35, zoom 1. The bathroom orbits half a tile in front
    /// of the shower, {0, floorY + ROOM_HEIGHT / 2, SHOWER_FRONT + FLOOR_TILE_SIZE / 2} with
    /// floorY −2.4, ROOM_HEIGHT 8.6, SHOWER_FRONT = ROOM_BACK_Z + 1.5 tiles = −5.125 + 5.25; the
    /// sauna and kitchen orbit {0, 3.1, 0}.
    static let all = [
        HomeCase(room: "bathroom", center: Vec3(0, -2.4 + 8.6 / 2, (-5.125 + 1.5 * 3.5) + 3.5 / 2),
                 roomMin: SIMD3(-7, -2.4, -5.125), roomMax: SIMD3(7, Float(-2.4 + 8.6), Float(-5.125 + 3 * 3.5))),
        HomeCase(room: "sauna", center: Vec3(0, 3.1, 0), roomMin: SIMD3(-7, 0, -5.25), roomMax: SIMD3(7, 8.6, 5.25)),
        HomeCase(room: "kitchen", center: Vec3(0, 3.1, 0), roomMin: SIMD3(-7, 0, -5.25), roomMax: SIMD3(7, 8.6, 5.25)),
    ]
}

/// A matrix as rows, for writing expectations the way they read on paper.
typealias Rows = [[Double]]

func rows(_ m: Transform) -> Rows { (0..<4).map { row in (0..<4).map { m[row, $0] } } }

func expectClose(_ a: Rows, _ b: Rows, _ tolerance: Double = 1e-12, sourceLocation: SourceLocation = #_sourceLocation) {
    let close = zip(a, b).allSatisfy { zip($0, $1).allSatisfy { abs($0 - $1) <= tolerance } }
    #expect(close, "\(a) ≠ \(b)", sourceLocation: sourceLocation)
}

/// cameraApplyView by hand: T(−panX, −panY, −20) · Rx(ph) · Ry(th) · T(−center). Rx(ph) · Ry(th)
/// multiplied out is
///     ⎡  cos th          0        sin th        ⎤
///     ⎢  sin ph sin th   cos ph  −sin ph cos th ⎥
///     ⎣ −cos ph sin th   sin ph   cos ph cos th ⎦
/// and the translation is −R · center + (−panX, −panY, −20).
func handView(azimuth: Double, elevation: Double, panX: Double = 0, panY: Double = 0, center c: Vec3) -> Rows {
    let ct = cos(azimuth * .pi / 180), st = sin(azimuth * .pi / 180)
    let cp = cos(elevation * .pi / 180), sp = sin(elevation * .pi / 180)
    let r: Rows = [[ct, 0, st], [sp * st, cp, -sp * ct], [-cp * st, sp, cp * ct]]
    let t = [-panX, -panY, -20.0]
    return (0..<3).map { i in r[i] + [t[i] - (r[i][0] * c.x + r[i][1] * c.y + r[i][2] * c.z)] } + [[0, 0, 0, 1]]
}

/// glOrtho(−w, w, −h, h, 0.1, 40) with w = dim · max(1, aspect), h = dim · max(1, 1 / aspect).
func handProjection(halfHeight dim: Double, aspect: Double) -> Rows {
    let w = dim * max(1, aspect), h = dim * max(1, 1 / aspect)
    return [[1 / w, 0, 0, 0], [0, 1 / h, 0, 0], [0, 0, -2 / 39.9, -40.1 / 39.9], [0, 0, 0, 1]]
}

@Suite struct OrbitCameraTests {
    static func homeCamera(_ home: HomeCase) -> OrbitCamera {
        var camera = OrbitCamera(windowWidth: 1000, windowHeight: 700)
        camera.setHome(CameraHome(azimuth: 35, elevation: 35, zoom: 1, center: home.center), roomMin: home.roomMin,
                       roomMax: home.roomMax)
        return camera
    }

    @Test(arguments: HomeCase.all)
    func homeView(_ home: HomeCase) {
        let camera = Self.homeCamera(home)
        #expect(camera.pose == CameraPose(azimuth: 35, elevation: 35, halfHeight: 10))
        #expect(camera.zoom == 1)
        expectClose(rows(camera.view), handView(azimuth: 35, elevation: 35, center: home.center))
        expectClose(rows(camera.projection), handProjection(halfHeight: 10, aspect: 1000.0 / 700))
        // Half the box's diagonal, its sides subtracted in Float.
        let spans = (0..<3).map { Double(home.roomMax[$0] - home.roomMin[$0]) }
        #expect(camera.panLimit == (spans[0] * spans[0] + spans[1] * spans[1] + spans[2] * spans[2]).squareRoot() / 2)
    }

    @Test func bathroomHomeNumbers() {
        // The bathroom's home view written out: cos 35° = 0.819152…, sin 35° = 0.573576…
        let view = rows(Self.homeCamera(HomeCase.all[0]).view)
        expectClose([view[0]], [[0.8191520442889918, 0, 0.573576436351046, -1.0754558181582112]], 1e-12)
        expectClose([view[1]], [[0.32898992833716556, 0.8191520442889918, -0.46984631039295416, -0.6754270521622953]], 1e-12)
        expectClose([view[2]], [[-0.46984631039295416, 0.573576436351046, 0.6710100716628343, -22.3479391134348]], 1e-12)
        let projection = rows(Self.homeCamera(HomeCase.all[0]).projection)
        expectClose([projection[0]], [[0.07, 0, 0, 0]], 1e-15)
        expectClose([projection[2]], [[0, 0, -0.050125313283208024, -1.005012531328321]], 1e-15)
    }

    @Test(arguments: HomeCase.all)
    func overheadEasesThenSettlesExactly(_ home: HomeCase) {
        var camera = Self.homeCamera(home)
        camera.overhead()
        // k = 1 − e^(−(1/60) / 0.1): the largest gap, 55° of elevation, shrinks by e^(−1/6) a
        // step. It is measured before each step, 55 e^(−(n−1)/6), and first falls to 1e-3 at
        // n = 67 (55 e^(−11) = 9.2e-4; at n = 66, 1.08e-3), when the pose snaps to the goal.
        var moving: [Bool] = []
        for _ in 0..<67 { moving.append(camera.update(dt: 1.0 / 60)) }
        #expect(moving == Array(repeating: true, count: 66) + [false])
        #expect(camera.pose == CameraPose(azimuth: 0, elevation: 90, halfHeight: 10))
        expectClose(rows(camera.view), handView(azimuth: 0, elevation: 90, center: home.center))
        let settled = !camera.update(dt: 1.0 / 60)
        #expect(settled)

        camera.reset()
        while camera.update(dt: 1.0 / 60) {}
        #expect(camera.pose == camera.home)
        expectClose(rows(camera.view), handView(azimuth: 35, elevation: 35, center: home.center))
    }

    @Test func zoomKeepsThePointUnderThePointer() {
        var camera = Self.homeCamera(HomeCase.all[0])
        // A right click at 750, 175 of 1000 × 700: dim 10 → 6. The pointer sits at
        // (2 · 750 / 1000 − 1) · 10 · (1000 / 700) = 7.142857 across and (1 − 2 · 175 / 700) · 10 = 5
        // up; the pan moves by those times 1 − 0.6.
        camera.rightButtonDown(x: 750, y: 175, shift: false)
        #expect(camera.goal.halfHeight == 6)
        #expect(abs(camera.goal.panX - 7.142857142857143 * 0.4) < 1e-12)
        #expect(abs(camera.goal.panY - 2) < 1e-12)
        // The scene point under the pointer stays: pan + pointer offset at the new size.
        #expect(abs(camera.goal.panX + 0.5 * 6 * (1000.0 / 700) - 7.142857142857143) < 1e-12)
        #expect(camera.isActive)
        while camera.update(dt: 1.0 / 60) {}
        expectClose(rows(camera.view), handView(azimuth: 35, elevation: 35, panX: camera.goal.panX, panY: 2,
                                               center: HomeCase.all[0].center))
        expectClose(rows(camera.projection), handProjection(halfHeight: 6, aspect: 1000.0 / 700))

        // Shift zooms out by 1 / 0.6; past the closest zoom a right click jumps to the farthest.
        camera.rightButtonDown(x: 750, y: 175, shift: true)
        #expect(abs(camera.goal.halfHeight - 10) < 1e-12)
        // 10 → 6 → 3.6 → 2.16 → 1.5 (clamped).
        for _ in 0..<4 { camera.rightButtonDown(x: 500, y: 350, shift: false) }
        #expect(camera.goal.halfHeight == OrbitCamera.minHalfHeight)
        camera.rightButtonDown(x: 10, y: 10, shift: false)
        #expect(camera.goal.halfHeight == OrbitCamera.maxHalfHeight && camera.goal.panX == 0 && camera.goal.panY == 0)
    }

    @Test func scrollAndPinchZoomAtThePointer() {
        var camera = Self.homeCamera(HomeCase.all[1])
        camera.pointerMoved(x: 500, y: 350)
        camera.scroll(deltaY: 2, precise: false)
        #expect(abs(camera.goal.halfHeight - 10 * exp(-0.3)) < 1e-12)
        #expect(camera.goal.panX == 0 && camera.goal.panY == 0, "the window's center stays put")
        camera.magnify(by: -0.5)
        #expect(abs(camera.goal.halfHeight - 10 * exp(-0.3) * exp(0.5)) < 1e-12)
        camera.wheelStep(up: false, x: 500, y: 350)
        #expect(abs(camera.goal.halfHeight - 10 * exp(-0.3) * exp(0.5) * exp(0.15)) < 1e-12)
    }

    @Test func dragRotatesPansAndClicks() {
        var camera = Self.homeCamera(HomeCase.all[0])
        camera.leftButtonDown(x: 100, y: 100, shift: false)
        camera.pointerDragged(x: 102, y: 101)
        #expect(!camera.isDragging, "under the 4 pixel threshold")
        let click = camera.leftButtonUp(x: 102, y: 101)
        #expect(click, "a click")

        camera.leftButtonDown(x: 100, y: 100, shift: false)
        camera.pointerDragged(x: 110, y: 120)
        #expect(camera.isDragging)
        #expect(abs(camera.goal.azimuth - 39) < 1e-12 && abs(camera.goal.elevation - 43) < 1e-12)
        camera.pointerDragged(x: 300, y: 1000)
        #expect(camera.goal.azimuth == 90 && camera.goal.elevation == 90, "clamped to the open quarter and straight down")
        let dragged = !camera.leftButtonUp(x: 300, y: 1000)
        #expect(dragged)

        // Shift pans: 2 · dim / height world units per pixel, clamped to the room's circle.
        camera.leftButtonDown(x: 500, y: 300, shift: true)
        camera.pointerDragged(x: 535, y: 300)
        #expect(abs(camera.goal.panX + 35 * 20.0 / 700) < 1e-12 && camera.goal.panY == 0)
        camera.pointerDragged(x: 5000, y: -4000)
        #expect(abs(hypot(camera.goal.panX, camera.goal.panY) - camera.panLimit) < 1e-12)
        let panned = !camera.leftButtonUp(x: 5000, y: -4000)
        #expect(panned)
    }

    @Test func arrowsTurnWhileHeld() {
        var camera = Self.homeCamera(HomeCase.all[2])
        camera.arrowKey(.right, isDown: true)
        camera.arrowKey(.down, isDown: true)
        let turning = camera.update(dt: 0.1)
        #expect(turning)
        #expect(abs(camera.goal.azimuth - 44) < 1e-12 && abs(camera.goal.elevation - 26) < 1e-12)
        camera.arrowKey(.right, isDown: false)
        camera.arrowKey(.down, isDown: false)
        while camera.update(dt: 1.0 / 60) {}
        #expect(camera.pose == camera.goal)
    }

    @Test func viewAndPortraitWindow() {
        var camera = Self.homeCamera(HomeCase.all[0])
        camera.setView(azimuth: 60, elevation: 20, zoom: 2, center: Vec3(1, 2, 3))
        #expect(camera.pose == CameraPose(azimuth: 60, elevation: 20, halfHeight: 5) && camera.pose == camera.goal)
        #expect(camera.home.azimuth == 35, "--view doesn't move the home")
        camera.resize(width: 700, height: 1000)
        expectClose(rows(camera.view), handView(azimuth: 60, elevation: 20, center: Vec3(1, 2, 3)))
        expectClose(rows(camera.projection), handProjection(halfHeight: 5, aspect: 0.7))
        camera.setView(azimuth: 10, elevation: 10, zoom: 1)
        #expect(camera.focus == Vec3(1, 2, 3), "no center keeps the focus")
    }
}

@Suite struct MirrorViewTests {
    /// A back-wall mirror like the bathroom's, facing the room.
    let mirror = Mirror(corners: [Vec3(-5.5, 1, -5.1), Vec3(-3, 1, -5.1), Vec3(-3, 4.5, -5.1), Vec3(-5.5, 4.5, -5.1)],
                        normal: Vec3(0, 0, 1))

    @Test func reflectionMirrorsThroughTheGlass() {
        let p = mirror.reflection.point(Vec3(1, 2, 3))
        #expect(abs(p.x - 1) < 1e-12 && abs(p.y - 2) < 1e-12 && abs(p.z - (2 * -5.1 - 3)) < 1e-12)
        let m = mirror.reflection
        let determinant = m[0, 0] * (m[1, 1] * m[2, 2] - m[1, 2] * m[2, 1]) - m[0, 1] * (m[1, 0] * m[2, 2] - m[1, 2] * m[2, 0])
            + m[0, 2] * (m[1, 0] * m[2, 1] - m[1, 1] * m[2, 0])
        #expect(abs(determinant + 1) < 1e-12, "a reflection flips the winding")
    }

    @Test func obliqueNearPlaneLiesOnTheGlass() throws {
        let camera = OrbitCameraTests.homeCamera(HomeCase.all[0])
        let view = mirror.reflectedView(camera.view)
        let projection = mirror.obliqueProjection(reflectedView: view, projection: camera.projection)
        #expect(projection != camera.projection)
        // Every point of the glass is at depth −1; the reflected room behind it is deeper.
        for corner in 0..<4 {
            let clip = projection * (view * SIMD4(mirror.corners[corner], 1))
            #expect(abs(clip.z / clip.w + 1) < 1e-9)
        }
        let behind = projection * (view * SIMD4(-4, 2, 0, 1))
        #expect(behind.z / behind.w > -1)
        // x, y and w are the camera's: only the third row changes.
        for column in 0..<4 {
            for row in [0, 1, 3] { #expect(projection[row, column] == camera.projection[row, column]) }
        }
    }

    @Test func scissorCoversTheGlassWithPadding() throws {
        let camera = OrbitCameraTests.homeCamera(HomeCase.all[0])
        let scissor = try #require(mirror.scissor(view: camera.view, projection: camera.projection, windowWidth: 1000,
                                                  windowHeight: 700))
        let padding = ceil(max(32, 0.35 * 0.1 * 700 + 4))
        for corner in 0..<4 {
            let clip = camera.projection * (camera.view * SIMD4(mirror.corners[corner], 1))
            let x = (clip.x / clip.w * 0.5 + 0.5) * 1000, y = (clip.y / clip.w * 0.5 + 0.5) * 700
            #expect(Double(scissor.x) <= x - padding + 1 && x + padding - 1 <= Double(scissor.x + scissor.width))
            #expect(Double(scissor.y) <= y - padding + 1 && y + padding - 1 <= Double(scissor.y + scissor.height))
        }
        #expect(scissor.x >= 0 && scissor.y >= 0 && scissor.x + scissor.width <= 1000 && scissor.y + scissor.height <= 700)
    }
}
