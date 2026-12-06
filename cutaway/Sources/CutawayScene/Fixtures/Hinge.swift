// A part that swings open and shut, like a door or a lid (hinge.c). The part reads `open` when
// it places itself; the room toggles it on a click and updates it each tick.

public struct Hinge: Sendable, Equatable {
    /// How long a full swing takes.
    public static let swingSeconds = 0.45

    /// 0 shut to 1 fully open, as drawn now.
    public private(set) var open: Double
    /// 0 or 1: where it is swinging to.
    public private(set) var goal: Double

    /// At rest, shut or fully open.
    public init(isOpen: Bool = false) {
        open = isOpen ? 1 : 0
        goal = open
    }

    /// Starts it swinging the other way.
    public mutating func toggle() { goal = 1 - goal }

    /// Swings it toward its goal, all the way in `swingSeconds`. Returns whether it moved.
    public mutating func update(dt: Double) -> Bool {
        let step = dt / Self.swingSeconds
        let delta = goal - open
        if delta == 0 { return false }
        open = abs(delta) <= step ? goal : open + Double(signOf: delta, magnitudeOf: step)
        return true
    }
}
