// What a room is to the renderer and the app (rooms.h, render.h): its objects in draw order,
// its lights and baked-light volumes, its translucent layers, and how it animates and answers
// clicks and keys. Rooms are value types advanced on the fixed 60 Hz clock.

/// How an object takes part in the passes (render.h's RenderObject flags).
public struct ObjectFlags: OptionSet, Sendable, Hashable {
    public let rawValue: UInt32
    public init(rawValue: UInt32) { self.rawValue = rawValue }
    /// Left out of the room's reflection probe.
    public static let notInRoomProbe = ObjectFlags(rawValue: 1 << 0)
    /// Left out of the local reflection probe.
    public static let notInLocalProbe = ObjectFlags(rawValue: 1 << 1)
    public static let notInProbes: ObjectFlags = [.notInRoomProbe, .notInLocalProbe]
    /// Draws from its own buffers (the shower figure): never recorded with the static geometry.
    public static let ownBuffers = ObjectFlags(rawValue: 1 << 2)
    /// Only a click target; its visible form draws elsewhere.
    public static let pickOnly = ObjectFlags(rawValue: 1 << 3)
    /// Redraws its lit geometry with its current material (lamps that switch on and off).
    public static let dynamicMaterial = ObjectFlags(rawValue: 1 << 4)
}

/// Lights by index: bit i is light i.
public struct LightMask: OptionSet, Sendable, Hashable {
    public let rawValue: UInt32
    public init(rawValue: UInt32) { self.rawValue = rawValue }
    public init(light index: Int) { rawValue = 1 << UInt32(index) }
}

/// One light (render.h's RenderLight). World space; colours linear.
public struct Light: Sendable, Equatable {
    public var position: SIMD3<Float> = .zero
    /// Lights every surface and colours its highlights.
    public var diffuse: SIMD3<Float> = .zero
    /// Colours only the glints on water, rain and wet glass.
    public var specular: SIMD3<Float> = .zero
    public var linear: Float = 0
    public var quadratic: Float = 0
    /// Size of the glowing part: softens shadows, widens highlights.
    public var radius: Float = 0
    /// How far around a shadow edge to look for blockers.
    public var shadowSearch: Float = 0
    /// Unit normal for a one-sided light; zero for one that shines all round.
    public var inward: SIMD3<Float> = .zero
    /// A sunlit opening: half width and height, light offset, half mullion.
    public var aperture: SIMD4<Float> = .zero
    /// Ratio of its length to width.
    public var stretch: Float = 0
    /// Unit world direction of its length; zero means +Y.
    public var stretchAxis: SIMD3<Float> = .zero
    /// Inside the frosted enclosure: light leaving it is diffused.
    public var frosted = false

    public init() {}

    /// The same light switched off: no diffuse or specular, everything else kept.
    public var dark: Light {
        var light = self
        light.diffuse = .zero
        light.specular = .zero
        return light
    }
}

/// A rectangular mirror: corners counter-clockwise seen from the reflective side.
public struct Mirror: Sendable, Equatable {
    public var corners: [4 of Vec3]
    public var normal: Vec3

    public init(corners: [4 of Vec3], normal: Vec3) {
        self.corners = corners
        self.normal = normal
    }

    public static func == (a: Mirror, b: Mirror) -> Bool {
        a.normal == b.normal && (0..<4).allSatisfy { a.corners[$0] == b.corners[$0] }
    }
}

/// The frosted shower enclosure: its left x and front z, and the frosted band's bottom and top.
public struct FrostedEnclosure: Sendable, Equatable {
    public var left, front, bottom, top: Float
    public init(left: Float, front: Float, bottom: Float, top: Float) {
        self.left = left
        self.front = front
        self.bottom = bottom
        self.top = top
    }
}

/// The door in the enclosure's front: its left and right x and how far open it is, 0…1.
public struct Doorway: Sendable, Equatable {
    public var left, right, open: Float
    public init(left: Float, right: Float, open: Float) {
        self.left = left
        self.right = right
        self.open = open
    }
}

/// The parts of a room's render description that are not objects or lights (render.h's
/// RenderScene).
public struct SceneEnvironment: Sendable, Equatable {
    /// Where the two reflection probes see the room from: an open spot mid-room, and a local
    /// spot that needs reflections without parallax.
    public var roomProbeCenter: SIMD3<Float> = .zero
    public var localProbeCenter: SIMD3<Float> = .zero
    /// The room's box: it sizes the indirect light grid and the shadows' range.
    public var roomMin: SIMD3<Float> = .zero
    public var roomMax: SIMD3<Float> = .zero
    /// Indirect light arriving through the cut-away ceiling and walls.
    public var openSideLight: SIMD3<Float> = .zero
    /// Linear colour reflected through the cutaway openings.
    public var openReflectionColor: SIMD3<Float> = .zero
    public var frostedEnclosure: FrostedEnclosure?

    public init() {}
}

/// The backdrop gradient behind a room, linear colours.
public struct Backdrop: Sendable, Equatable {
    public var bottom, top: SIMD3<Float>
    public init(bottom: SIMD3<Float>, top: SIMD3<Float>) {
        self.bottom = bottom
        self.top = top
    }
}

/// Where the orbit camera starts in a room.
public struct CameraHome: Sendable, Equatable {
    public var azimuth, elevation, zoom: Double
    public var center: Vec3
    public init(azimuth: Double, elevation: Double, zoom: Double, center: Vec3) {
        self.azimuth = azimuth
        self.elevation = elevation
        self.zoom = zoom
        self.center = center
    }
}

/// What a click asks of the app (rooms.h's ROOM_* flags).
public struct RoomResponse: OptionSet, Sendable, Hashable {
    public let rawValue: UInt8
    public init(rawValue: UInt8) { self.rawValue = rawValue }
    /// The lights changed: re-bake the room's lighting.
    public static let relight = RoomResponse(rawValue: 1)
    /// Switch between day and night.
    public static let toggleDaylight = RoomResponse(rawValue: 2)
}

/// One opaque part of a room, as its object enum describes it.
public protocol SceneObject: CaseIterable, Hashable, Sendable where AllCases: RandomAccessCollection {
    associatedtype Target: PickTarget
    /// The object's name, as the original project names it.
    var name: String { get }
    var flags: ObjectFlags { get }
    /// Lights it casts no shadow from (a lamp's own shade).
    var noShadowFrom: LightMask { get }
    /// What a click on it reports.
    var pick: Target? { get }
    /// Whether it has a per-frame transform (`Room.placement(of:)`).
    var isMovable: Bool { get }
}

extension SceneObject {
    public var flags: ObjectFlags { [] }
    public var noShadowFrom: LightMask { [] }
    public var pick: Target? { nil }
    public var isMovable: Bool { false }
}

/// A room's clickable parts. Raw values are the reference's pick ids, which the click
/// parity checks compare.
public protocol PickTarget: RawRepresentable<Int32>, CaseIterable, Hashable, Sendable {
    /// As the HUD names it.
    var name: String { get }
}

/// A room. Static geometry draws once from `draw(_:into:)`; everything that changes reads the
/// room's state each frame.
public protocol Room {
    associatedtype Object: SceneObject

    /// The reference's room id ("bathroom", "sauna", "kitchen").
    static var id: String { get }
    /// As the HUD shows it.
    static var name: String { get }
    var home: CameraHome { get }

    /// The room's lights, at most 8; indices are what `LightMask` names.
    var lights: [Light] { get }
    var environment: SceneEnvironment { get }
    var backdrop: Backdrop { get }
    /// The mirror's glass, if the room has one.
    var mirror: Mirror? { get }
    /// The frosted enclosure's doorway, read every frame, if it has one.
    var doorway: Doorway? { get }

    /// Draws one object in its own space: what `placement(of:)` then moves for a movable one.
    /// The drawing must not change while the room is shown, except for `.dynamicMaterial`
    /// objects, whose materials follow the room's state.
    func draw(_ object: Object, into builder: inout MeshBuilder)
    /// The current transform of a movable object.
    func placement(of object: Object) -> Transform
    /// The mirror glass, for the reflection pass, if the room has a mirror.
    func drawMirrorGlass(into builder: inout MeshBuilder)
    /// Water, steam and other layers over the opaque scene, at the frame's time, for the pass
    /// whose view is `view` (the camera's, or the mirror pass's reflected one): layers that sort
    /// themselves draw back to front from it.
    func drawTranslucent(into builder: inout MeshBuilder, view: Transform)

    /// Each time the room is shown, before its scene is baked.
    mutating func enter()
    /// At startup, on entry, and when N or a click toggles it, for rooms with day and night.
    mutating func setDaylight(_ day: Bool)
    /// Each frame before the scene is drawn: samples `time` (the scene clock, in seconds) so
    /// every pass draws the same moment.
    mutating func beginFrame(time: Double)
    /// Each animation tick. Returns whether a clickable part moved.
    mutating func update(dt: Double, time: Double) -> Bool
    /// Whether the room animates at all; the scene clock stops while a static room is shown.
    var isAnimated: Bool { get }
    /// A click on a target.
    mutating func activate(_ target: Object.Target, time: Double) -> RoomResponse
    /// The HUD line, or nil for the room's name.
    var status: String? { get }
    /// Keys the app doesn't use itself.
    mutating func keyDown(_ key: Character, time: Double)
    /// Every room hears every key release, shown or not.
    mutating func keyUp(_ key: Character, time: Double)
}

extension Room {
    public var mirror: Mirror? { nil }
    public var doorway: Doorway? { nil }
    public func placement(of object: Object) -> Transform { .identity }
    public func drawMirrorGlass(into builder: inout MeshBuilder) {}
    public func drawTranslucent(into builder: inout MeshBuilder, view: Transform) {}
    public mutating func enter() {}
    public mutating func setDaylight(_ day: Bool) {}
    public mutating func beginFrame(time: Double) {}
    public mutating func update(dt: Double, time: Double) -> Bool { false }
    public var isAnimated: Bool { true }
    public mutating func activate(_ target: Object.Target, time: Double) -> RoomResponse { [] }
    public var status: String? { nil }
    public mutating func keyDown(_ key: Character, time: Double) {}
    public mutating func keyUp(_ key: Character, time: Double) {}
}

/// A room with no clickable parts.
public enum NoTarget: Int32, PickTarget {
    case nothing
    public var name: String { "nothing" }
}
