// A window: the sky behind it, its frame and sill, the light through it and the backdrop it
// shows by day and night (window_fixture.c).

public struct WindowFixture: Sendable, Equatable {
    static let trim = 0.13, mullion = 0.065, lightOffset = 0.25

    /// The aperture's center on the inside wall face. Yaw turns the inward-facing +Z normal
    /// about world Y.
    public var placement: Placement
    /// The opening before the frame is fitted.
    public var width, height: Double

    public init(placement: Placement, width: Double, height: Double) {
        self.placement = placement
        self.width = width
        self.height = height
    }

    public func draw(into b: inout MeshBuilder, daylight: Bool) {
        let halfWidth = width / 2, halfHeight = height / 2
        let nightLow = SIMD3<Float>(0.105, 0.135, 0.19)
        let nightHigh = SIMD3<Float>(0.040, 0.058, 0.10)
        let dayLow = SIMD3<Float>(1.0, 0.98, 0.94)
        let dayHigh = SIMD3<Float>(0.94, 0.97, 1.0)
        let sunnyRadiance = SIMD4<Float>(58.0, 58.0, 56.5, 1)

        b.withSavedTransform { b in
            b.apply(placement)
            b.beginSurfaceMaterial(.unlit)
            b.material(.emission(daylight ? sunnyRadiance : lampAmbient))
            b.primitive(.quads) { b in
                b.normal(0, 0, 1)
                b.color(daylight ? dayLow : nightLow)
                b.vertex(-halfWidth, -halfHeight, -0.14)
                b.vertex(halfWidth, -halfHeight, -0.14)
                b.color(daylight ? dayHigh : nightHigh)
                b.vertex(halfWidth, halfHeight, -0.14)
                b.vertex(-halfWidth, halfHeight, -0.14)
            }
            b.material(.emission(lampAmbient))

            b.beginSurfaceMaterial(.matte)
            b.color(0.16, 0.18, 0.20)
            for side in [-1.0, 1.0] {
                b.box(side * halfWidth, 0, -0.035, width: Self.trim, height: height + Self.trim, depth: 0.23)
                b.box(0, side * halfHeight, -0.035, width: width - Self.trim, height: Self.trim, depth: 0.23)
            }
            b.box(0, 0, -0.075, width: Self.mullion, height: height - Self.trim, depth: 0.15)
            b.color(0.59, 0.61, 0.62)
            b.box(0, -halfHeight - 0.075, 0.035, width: width + 0.22, height: 0.08, depth: 0.36)
            b.endMaterial()
        }
    }

    /// The light the window lets in: sunlight by day, dark at night.
    public func light(daylight: Bool) -> Light {
        let radius = min(width, height) * 0.34
        let strength: Float = daylight ? Float((width * height).squareRoot() * 0.86) : 0
        let position = placement.point(Vec3(0, 0, Self.lightOffset))
        let inward = placement.direction(Vec3(0, 0, 1))
        var light = Light()
        light.position = SIMD3<Float>(position)
        light.inward = SIMD3<Float>(inward)
        light.aperture = SIMD4<Float>(SIMD4((width - Self.trim) / 2, (height - Self.trim) / 2, Self.lightOffset,
                                            Self.mullion / 2))
        light.diffuse = SIMD3(strength, strength * 0.94, strength * 0.81)
        light.specular = SIMD3(strength * 0.71, strength * 0.66, strength * 0.56)
        light.linear = 0.12
        light.quadratic = 0.028
        light.radius = Float(radius)
        light.shadowSearch = Float(0.55 * radius)
        light.stretch = Float(height / width)
        return light
    }

    /// The sky behind a room with windows.
    public static func backdrop(daylight: Bool) -> Backdrop {
        daylight
            ? Backdrop(bottom: SIMD3(0.77, 0.85, 0.92), top: SIMD3(0.45, 0.62, 0.79))
            : Backdrop(bottom: SIMD3(0.035, 0.041, 0.054), top: SIMD3(0.105, 0.122, 0.155))
    }

    /// The colour a room with windows reflects through its cutaway openings.
    public static func openReflectionColor(daylight: Bool) -> SIMD3<Float> {
        daylight ? SIMD3(0.56, 0.60, 0.63) : SIMD3(0.012, 0.016, 0.023)
    }
}
