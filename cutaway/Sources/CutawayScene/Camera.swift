// The orbit camera (camera.c): an orthographic view that orbits the room's center and eases
// toward the pose its input asks for.
//
// Pixel convention: every position these methods take is in GLUT's window pixels, as the
// reference receives them. x runs right and y runs down from the window's top-left corner. The
// window is `windowWidth` × `windowHeight` of those pixels (points on a Retina display, not
// backing pixels). A position of −1, −1 means the pointer is outside the window.

#if canImport(Darwin)
internal import Darwin
#else
internal import Glibc
#endif

/// A camera pose (camera.h's Camera).
public struct CameraPose: Sendable, Equatable {
    /// Degrees about +Y (`th`), as the HUD shows it.
    public var azimuth: Double
    /// Degrees above the horizon (`ph`), as the HUD shows it.
    public var elevation: Double
    /// Shift of the view in screen-aligned world units.
    public var panX, panY: Double
    /// The orthographic half-height on a landscape window (`dim`); the HUD's zoom is
    /// `OrbitCamera.defaultHalfHeight / halfHeight`.
    public var halfHeight: Double

    public init(azimuth: Double, elevation: Double, panX: Double = 0, panY: Double = 0, halfHeight: Double) {
        self.azimuth = azimuth
        self.elevation = elevation
        self.panX = panX
        self.panY = panY
        self.halfHeight = halfHeight
    }
}

/// The reference's camera as a value: input sets a goal pose, `update(dt:)` eases the drawn
/// pose toward it, and `view` and `projection` are the matrices `cameraApplyView` builds.
public struct OrbitCamera: Sendable {
    public static let defaultAzimuth = 35.0
    public static let defaultElevation = 35.0
    public static let overheadElevation = 90.0
    /// The half-height at zoom 1 (`DEFAULT_ZOOM`).
    public static let defaultHalfHeight = 10.0
    /// The closest view (`MIN_ZOOM`).
    public static let minHalfHeight = 1.5
    /// The farthest view (`MAX_ZOOM`).
    public static let maxHalfHeight = 15.0
    static let zoomStep = 0.6
    static let scrollZoomRate = 0.15
    static let trackpadZoomRate = 0.01
    static let dragDegreesPerPixel = 0.4
    /// Degrees per second while an arrow key is held.
    static let turnSpeed = 90.0
    static let minElevation = 5.0
    /// The room is open only at the front and left: past this arc the view is behind a wall.
    static let minAzimuth = 0.0
    static let maxAzimuth = 90.0
    static let smoothTime = 0.1
    public static let nearPlane = 0.1
    /// The eye sits this far from the orbit center, outside every room.
    public static let viewDistance = 20.0
    static let fullTurn = 360.0
    static let defaultPose = CameraPose(azimuth: defaultAzimuth, elevation: defaultElevation, halfHeight: defaultHalfHeight)

    public enum Arrow: Sendable, CaseIterable {
        case left, right, up, down
    }

    private enum DragMode: Sendable {
        case none, rotate, pan
    }

    /// The pose drawn this frame (`cam`).
    public private(set) var pose = OrbitCamera.defaultPose
    /// The pose the input asked for (`goal`).
    public private(set) var goal = OrbitCamera.defaultPose
    /// The room's starting pose, which `reset()` returns to: all zero until `setHome`, as the
    /// reference's static is.
    public private(set) var home = CameraPose(azimuth: 0, elevation: 0, halfHeight: 0)
    /// The point the camera orbits.
    public private(set) var focus = Vec3.zero
    /// How far the view center may pan from the focus: half the room's diagonal.
    public private(set) var panLimit = 0.0
    /// Whether the camera is still moving: `update(dt:)` does nothing once it has settled.
    public private(set) var isActive = false
    /// Where the pointer last was (`mouseX`, `mouseY`), or −1, −1 once it has left the window.
    public private(set) var pointerX = -1
    public private(set) var pointerY = -1
    public private(set) var isPointerInside = false
    /// A press has moved past the click threshold: the pointer is dragging the view.
    public private(set) var isDragging = false
    public private(set) var windowWidth = 1
    public private(set) var windowHeight = 1
    private var aspect = 1.0
    private var held: Set<Arrow> = []
    private var dragMode = DragMode.none
    private var dragX = 0
    private var dragY = 0

    /// A camera for a window of this size, as the reference's is after its first reshape.
    public init(windowWidth: Int = 1000, windowHeight: Int = 700) {
        resize(width: windowWidth, height: windowHeight)
    }

    // MARK: Matrices

    /// The projection `cameraApplyView` loads: an orthographic box `halfHeight` high (wider on
    /// a landscape window, taller on a portrait one) from the near plane to twice the view
    /// distance.
    public var projection: Transform {
        let halfWidth = pose.halfHeight * max(1, aspect)
        let halfHeight = pose.halfHeight * max(1, 1 / aspect)
        return .orthographic(left: -halfWidth, right: halfWidth, bottom: -halfHeight, top: halfHeight,
                             near: Self.nearPlane, far: 2 * Self.viewDistance)
    }

    /// The modelview `cameraApplyView` builds: pan and back off, tilt by the elevation, turn by
    /// the azimuth, then center on the focus, each multiplied on the right as GL does.
    public var view: Transform {
        .translation(-pose.panX, -pose.panY, -Self.viewDistance)
            * .rotation(degrees: pose.elevation, axis: Vec3(1, 0, 0))
            * .rotation(degrees: pose.azimuth, axis: Vec3(0, 1, 0))
            * .translation(-focus.x, -focus.y, -focus.z)
    }

    /// The HUD's zoom.
    public var zoom: Double { Self.defaultHalfHeight / pose.halfHeight }

    // MARK: Views

    /// The window's size in GLUT pixels (`cameraResize`); a zero size counts as 1 as the
    /// reference's reshape makes it.
    public mutating func resize(width: Int, height: Int) {
        windowWidth = max(1, width)
        windowHeight = max(1, height)
        aspect = Double(windowWidth) / Double(windowHeight)
    }

    /// Jumps straight to a view (`cameraSetView`, `--view`): zoom as the HUD shows it, orbiting
    /// `center`, or the current focus when it is nil.
    public mutating func setView(azimuth: Double, elevation: Double, zoom: Double, center: Vec3? = nil) {
        goal = CameraPose(azimuth: azimuth, elevation: elevation, halfHeight: Self.defaultHalfHeight / zoom)
        pose = goal
        if let center { focus = center }
    }

    /// A room's starting view (`cameraSetHome`): jumps there, makes it the view `reset()`
    /// returns to, and drops any drag or held arrow.
    public mutating func setHome(azimuth: Double, elevation: Double, zoom: Double, center: Vec3, panLimit: Double) {
        setView(azimuth: azimuth, elevation: elevation, zoom: zoom, center: center)
        home = pose
        self.panLimit = panLimit
        isActive = false
        isDragging = false
        dragMode = .none
        held = []
    }

    /// A room's home as `switchRoom` sets it: the pan limit is half the diagonal of the room's
    /// box, its sides subtracted in Float as the reference's GLfloat box is.
    public mutating func setHome(_ home: CameraHome, roomMin: SIMD3<Float>, roomMax: SIMD3<Float>) {
        var diagonalSquared = 0.0
        for axis in 0..<3 {
            let span = Double(roomMax[axis] - roomMin[axis])
            diagonalSquared += span * span
        }
        setHome(azimuth: home.azimuth, elevation: home.elevation, zoom: home.zoom, center: home.center,
                panLimit: diagonalSquared.squareRoot() / 2)
    }

    /// Key O: eases to a view straight down.
    public mutating func overhead() {
        goal.azimuth = 0
        goal.elevation = Self.overheadElevation
        start()
    }

    /// Key 0: eases back to the room's home view.
    public mutating func reset() {
        goal = home
        start()
    }

    // MARK: Easing

    /// One animation tick: turns for held arrows, then eases the pose a frame-rate independent
    /// step toward the goal. Returns whether the camera is still moving.
    public mutating func update(dt: Double) -> Bool {
        guard isActive else { return false }
        applyHeldInput(dt: dt)
        isActive = step(dt: dt) || !held.isEmpty
        return isActive
    }

    private mutating func applyHeldInput(dt: Double) {
        let turn = Self.turnSpeed * dt
        let across = Double((held.contains(.right) ? 1 : 0) - (held.contains(.left) ? 1 : 0))
        let upDown = Double((held.contains(.up) ? 1 : 0) - (held.contains(.down) ? 1 : 0))
        goal.azimuth = Self.clampAzimuth(goal.azimuth + turn * across)
        goal.elevation = Self.clampElevation(goal.elevation + turn * upDown)
    }

    /// Exponential easing; false once every gap is within 1e-3, when the pose snaps to the goal.
    private mutating func step(dt: Double) -> Bool {
        let k = 1 - exp(-dt / Self.smoothTime)
        func approach(_ value: inout Double, _ delta: Double) -> Double {
            value += delta * k
            return abs(delta)
        }
        var gap = 0.0
        gap = max(gap, approach(&pose.azimuth, (goal.azimuth - pose.azimuth).remainder(dividingBy: Self.fullTurn)))
        gap = max(gap, approach(&pose.elevation, goal.elevation - pose.elevation))
        gap = max(gap, approach(&pose.panX, goal.panX - pose.panX))
        gap = max(gap, approach(&pose.panY, goal.panY - pose.panY))
        gap = max(gap, approach(&pose.halfHeight, goal.halfHeight - pose.halfHeight))
        pose.azimuth = pose.azimuth.truncatingRemainder(dividingBy: Self.fullTurn)
        if gap > 1e-3 { return true }
        pose = goal
        return false
    }

    private mutating func start() { isActive = true }

    private static func clampAzimuth(_ azimuth: Double) -> Double { max(minAzimuth, min(maxAzimuth, azimuth)) }
    private static func clampElevation(_ elevation: Double) -> Double {
        max(minElevation, min(overheadElevation, elevation))
    }

    // MARK: Pointer input

    /// The pointer entered the window (GLUT's entry callback).
    public mutating func pointerEntered() { isPointerInside = true }

    /// The pointer left the window: its position is forgotten.
    public mutating func pointerExited() {
        isPointerInside = false
        pointerX = -1
        pointerY = -1
    }

    /// The pointer moved with no button down (GLUT's passive motion).
    public mutating func pointerMoved(x: Int, y: Int) {
        pointerX = x
        pointerY = y
        isPointerInside = x >= 0 && y >= 0 && x < windowWidth && y < windowHeight
    }

    /// Puts the pointer at a position without an event (`--mouse`).
    public mutating func setPointer(x: Int, y: Int) {
        pointerX = x
        pointerY = y
    }

    /// The left button went down: a drag rotates, or pans with shift.
    public mutating func leftButtonDown(x: Int, y: Int, shift: Bool) {
        pointerMoved(x: x, y: y)
        dragMode = shift ? .pan : .rotate
        isDragging = false
        dragX = x
        dragY = y
    }

    /// The left button came up. Returns true when the press was a click at `x`, `y` (an
    /// unshifted press inside the window that never moved 4 pixels): the app picks there.
    public mutating func leftButtonUp(x: Int, y: Int) -> Bool {
        pointerMoved(x: x, y: y)
        let click = dragMode == .rotate && !isDragging && isPointerInside && !pastClickThreshold(x: x, y: y)
        dragMode = .none
        isDragging = false
        return click
    }

    /// The right button went down: zoom in toward the pointer, out with shift; at the closest
    /// zoom, jump back to the farthest view of the whole room.
    public mutating func rightButtonDown(x: Int, y: Int, shift: Bool) {
        pointerMoved(x: x, y: y)
        if shift {
            zoom(atX: x, y: y, factor: 1 / Self.zoomStep)
        } else if goal.halfHeight <= Self.minHalfHeight {
            goal.halfHeight = Self.maxHalfHeight
            goal.panX = 0
            goal.panY = 0
            start()
        } else {
            zoom(atX: x, y: y, factor: Self.zoomStep)
        }
    }

    /// Any other button event: GLUT reports the position with it.
    public mutating func otherButton(x: Int, y: Int) { pointerMoved(x: x, y: y) }

    /// A wheel click (GLUT buttons 3 and 4): one scroll step toward the pointer, in when `up`.
    public mutating func wheelStep(up: Bool, x: Int, y: Int) {
        pointerMoved(x: x, y: y)
        scroll(deltaY: up ? 1 : -1, precise: false)
    }

    /// The pointer moved with a button down (GLUT's motion): past the click threshold it
    /// rotates the view, or pans it under a shifted press.
    public mutating func pointerDragged(x: Int, y: Int) {
        pointerMoved(x: x, y: y)
        if dragMode == .none || (!isDragging && !pastClickThreshold(x: x, y: y)) { return }
        isDragging = true
        if dragMode == .pan {
            let unitsPerPixel = 2 * goal.halfHeight * max(1, 1 / aspect) / Double(windowHeight)
            goal.panX -= unitsPerPixel * Double(x - dragX)
            goal.panY += unitsPerPixel * Double(y - dragY)
            clampPan()
            start()
        } else {
            rotate(byPixelsX: x - dragX, y: y - dragY)
        }
        dragX = x
        dragY = y
    }

    /// Turns the goal as a drag of this many pixels does (`cameraRotatePixels`).
    public mutating func rotate(byPixelsX dx: Int, y dy: Int) {
        goal.azimuth = Self.clampAzimuth(goal.azimuth + Self.dragDegreesPerPixel * Double(dx))
        goal.elevation = Self.clampElevation(goal.elevation + Self.dragDegreesPerPixel * Double(dy))
        start()
    }

    /// A scroll (macOS's `scrollingDeltaY`, positive away from the user) zooms in at the
    /// pointer; `precise` for trackpad deltas, which are finer than a wheel's.
    public mutating func scroll(deltaY: Double, precise: Bool) {
        zoom(atX: pointerX, y: pointerY, factor: exp(-deltaY * (precise ? Self.trackpadZoomRate : Self.scrollZoomRate)))
    }

    /// A pinch (macOS's `magnification`) zooms at the pointer.
    public mutating func magnify(by magnification: Double) {
        zoom(atX: pointerX, y: pointerY, factor: exp(-magnification))
    }

    /// Scales the goal's half-height by `factor` (clamped to the zoom range) while keeping the
    /// scene point under window pixel `x`, `y` where it is (`zoomAt`).
    public mutating func zoom(atX x: Int, y: Int, factor: Double) {
        let halfHeight = max(Self.minHalfHeight, min(Self.maxHalfHeight, goal.halfHeight * factor))
        let scale = halfHeight / goal.halfHeight
        let width = Double(windowWidth), height = Double(windowHeight)
        let cursorX = (2 * Double(x) / width - 1) * goal.halfHeight * max(1, aspect)
        let cursorY = (1 - 2 * Double(y) / height) * goal.halfHeight * max(1, 1 / aspect)
        goal.panX += cursorX * (1 - scale)
        goal.panY += cursorY * (1 - scale)
        goal.halfHeight = halfHeight
        clampPan()
        start()
    }

    private func pastClickThreshold(x: Int, y: Int) -> Bool {
        let dx = Double(x) - Double(dragX), dy = Double(y) - Double(dragY)
        return dx * dx + dy * dy >= 16
    }

    /// Keeps the view center over the room's bounding circle so the scene stays on screen.
    private mutating func clampPan() {
        let distance = hypot(goal.panX, goal.panY)
        if distance <= panLimit { return }
        goal.panX *= panLimit / distance
        goal.panY *= panLimit / distance
    }

    // MARK: Keys

    /// An arrow key went down or up: held arrows turn the view at a steady speed.
    public mutating func arrowKey(_ arrow: Arrow, isDown: Bool) {
        if isDown {
            held.insert(arrow)
            start()
        } else {
            held.remove(arrow)
        }
    }
}

extension Transform {
    /// `glOrtho`: maps the box onto −1…1 on each axis, looking down −Z.
    public static func orthographic(left: Double, right: Double, bottom: Double, top: Double, near: Double,
                                    far: Double) -> Transform {
        Transform(SIMD4(2 / (right - left), 0, 0, 0), SIMD4(0, 2 / (top - bottom), 0, 0),
                  SIMD4(0, 0, -2 / (far - near), 0),
                  SIMD4(-(right + left) / (right - left), -(top + bottom) / (top - bottom), -(far + near) / (far - near), 1))
    }
}
