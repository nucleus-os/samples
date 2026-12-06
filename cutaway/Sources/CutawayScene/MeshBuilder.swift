// Builds an object's geometry the way the reference draws it: a transform stack composed as
// GL composes it, current normal, colour and texture coordinate kept as GL keeps them (in
// Float), and primitives in their GL modes, so the vertex stream equals the reference's vertex
// for vertex. Each primitive is also triangulated into `indices` for the GPU.

/// The current vertex attributes, carried from one object's drawing into the next as GL's
/// current state is: an object that sets no colour draws in the one left before it.
public struct VertexAttributes: Sendable, Equatable {
    public var normal: SIMD3<Float> = SIMD3(0, 0, 1)
    public var color: SIMD4<Float> = SIMD4(1, 1, 1, 1)
    public var texCoord: SIMD2<Float> = .zero
    public init() {}
}

public struct MeshBuilder: ~Copyable {
    public private(set) var vertices = UniqueArray<MeshVertex>()
    /// Triangle list over `vertices`.
    public private(set) var indices = UniqueArray<UInt32>()
    public private(set) var primitives = UniqueArray<MeshPrimitive>()
    public private(set) var commands = UniqueArray<DrawCommand>()
    public private(set) var particles = UniqueArray<Particle>()
    public private(set) var attributes: VertexAttributes
    /// The current transform: from the coordinates calls take to the builder's space.
    public private(set) var transform = Transform.identity
    private var stack = UniqueArray<Transform>()
    private var open: (mode: PrimitiveMode, first: Int)?

    public init(attributes: VertexAttributes = VertexAttributes()) {
        self.attributes = attributes
    }

    // MARK: Transforms

    /// Runs `body` with the transform saved and restored around it (`glPushMatrix` …
    /// `glPopMatrix`).
    public mutating func withSavedTransform<Result: ~Copyable, Failure: Error>(
        _ body: (inout MeshBuilder) throws(Failure) -> Result
    ) throws(Failure) -> Result {
        pushTransform()
        defer { popTransform() }
        return try body(&self)
    }

    mutating func pushTransform() { stack.append(transform) }
    mutating func popTransform() { transform = stack.removeLast() }

    public mutating func translate(_ x: Double, _ y: Double, _ z: Double) {
        transform = transform * .translation(x, y, z)
    }
    public mutating func translate(_ v: Vec3) { translate(v.x, v.y, v.z) }

    public mutating func rotate(degrees: Double, _ x: Double, _ y: Double, _ z: Double) {
        transform = transform * .rotation(degrees: degrees, axis: Vec3(x, y, z))
    }

    public mutating func scale(_ x: Double, _ y: Double, _ z: Double) {
        transform = transform * .scaling(x, y, z)
    }

    public mutating func multiply(_ matrix: Transform) { transform = transform * matrix }
    public mutating func apply(_ placement: Placement) { multiply(placement.transform) }
    public mutating func apply(_ frame: MountFrame) { multiply(frame.transform) }
    /// Replaces the transform (`glLoadIdentity` and friends).
    public mutating func load(_ matrix: Transform) { transform = matrix }

    // MARK: Attributes

    public mutating func normal(_ x: Double, _ y: Double, _ z: Double) {
        attributes.normal = SIMD3(Float(x), Float(y), Float(z))
    }
    public mutating func normal(_ n: Vec3) { normal(n.x, n.y, n.z) }

    public mutating func color(_ r: Double, _ g: Double, _ b: Double, _ a: Double = 1) {
        attributes.color = SIMD4(Float(r), Float(g), Float(b), Float(a))
    }
    public mutating func color(_ c: SIMD4<Float>) { attributes.color = c }
    public mutating func color(_ c: SIMD3<Float>) { attributes.color = SIMD4(c, 1) }

    public mutating func texCoord(_ s: Double, _ t: Double) {
        attributes.texCoord = SIMD2(Float(s), Float(t))
    }

    // MARK: Primitives

    /// One primitive: `body` issues its vertices.
    public mutating func primitive<Failure: Error>(
        _ mode: PrimitiveMode, _ body: (inout MeshBuilder) throws(Failure) -> Void
    ) throws(Failure) {
        begin(mode)
        defer { end() }
        try body(&self)
    }

    mutating func begin(_ mode: PrimitiveMode) {
        precondition(open == nil, "nested primitive")
        open = (mode, vertices.count)
    }

    mutating func end() {
        guard let (mode, first) = open else { preconditionFailure("end without begin") }
        open = nil
        let count = vertices.count - first
        primitives.append(MeshPrimitive(mode: mode, vertices: first..<vertices.count, transform: transform))
        commands.append(.primitive(primitives.count - 1))
        triangulate(mode, first: first, count: count)
    }

    /// A vertex at `x, y, z` under the current transform, with the current attributes.
    public mutating func vertex(_ x: Double, _ y: Double, _ z: Double) {
        precondition(open != nil, "vertex outside a primitive")
        let p = transform.point(Vec3(x, y, z))
        let n = transform.normal(Vec3(Double(attributes.normal.x), Double(attributes.normal.y), Double(attributes.normal.z)))
        vertices.append(MeshVertex(
            position: SIMD3(Float(p.x), Float(p.y), Float(p.z)), normal: SIMD3(Float(n.x), Float(n.y), Float(n.z)),
            color: attributes.color, texCoord: attributes.texCoord))
    }
    public mutating func vertex(_ v: Vec3) { vertex(v.x, v.y, v.z) }

    private mutating func triangulate(_ mode: PrimitiveMode, first: Int, count: Int) {
        func triangle(_ a: Int, _ b: Int, _ c: Int) {
            indices.append(UInt32(first + a))
            indices.append(UInt32(first + b))
            indices.append(UInt32(first + c))
        }
        switch mode {
        case .triangles:
            for i in stride(from: 0, to: count - 2, by: 3) { triangle(i, i + 1, i + 2) }
        case .triangleStrip:
            if count >= 3 { for i in 0..<(count - 2) { i % 2 == 0 ? triangle(i, i + 1, i + 2) : triangle(i + 1, i, i + 2) } }
        case .triangleFan:
            if count >= 3 { for i in 1..<(count - 1) { triangle(0, i, i + 1) } }
        case .quads:
            for i in stride(from: 0, to: count - 3, by: 4) {
                triangle(i, i + 1, i + 2)
                triangle(i, i + 2, i + 3)
            }
        case .quadStrip:
            for i in stride(from: 0, to: count - 3, by: 2) {
                triangle(i, i + 1, i + 3)
                triangle(i, i + 3, i + 2)
            }
        }
    }

    // MARK: Materials and state

    public mutating func beginSurfaceMaterial(_ material: SurfaceMaterial) { commands.append(.surfaceMaterial(material)) }
    public mutating func beginTile(floor: Bool, join: Vec3, floorTilesPerSide: Int) {
        commands.append(.tile(TileParameters(floor: floor, join: join, floorTilesPerSide: Int32(floorTilesPerSide))))
    }
    public mutating func endMaterial() { commands.append(.endMaterial) }
    public mutating func bindTexture(_ texture: TextureName?) { commands.append(.texture(texture)) }
    public mutating func enable(_ capability: Capability) { commands.append(.capability(capability, enabled: true)) }
    public mutating func disable(_ capability: Capability) { commands.append(.capability(capability, enabled: false)) }
    public mutating func depthMask(_ write: Bool) { commands.append(.depthMask(write)) }
    public mutating func cullBackFaces() { commands.append(.cullBackFaces) }
    public mutating func material(_ parameter: MaterialParameter) { commands.append(.material(parameter)) }

    // MARK: Translucent layers

    public mutating func blendOver() { commands.append(.blendOver) }
    public mutating func beginWater(_ surface: WaterSurface) { commands.append(.water(surface)) }
    public mutating func beginPool(_ surface: WaterSurface, level: Double, footprint: WaterFootprint) {
        commands.append(.pool(surface, level: level, footprint: footprint))
    }
    public mutating func endWater() { commands.append(.waterEnd) }
    public mutating func beginShowerGlass(bottom: Double, top: Double, time: Double, spray: SIMD4<Float>) {
        commands.append(.showerGlass(bottom: bottom, top: top, time: time, spray: spray))
    }
    public mutating func beginShowerFloor(time: Double, rain: SIMD4<Float>, drain: SIMD3<Float>, flow: Double) {
        commands.append(.showerFloor(time: time, rain: rain, drain: drain, flow: flow))
    }
    public mutating func beginShowerRain(time: Double, flow: Double) { commands.append(.showerRain(time: time, flow: flow)) }
    public mutating func beginSteam(time: Double, opacity: Double) { commands.append(.steam(time: time, opacity: opacity)) }
    public mutating func endLayer() { commands.append(.layerEnd) }

    /// Draws particles (built with `ParticleList`), in the space they were built in.
    public mutating func drawParticles(_ list: borrowing ParticleList) {
        let first = particles.count
        for i in 0..<list.items.count { particles.append(list.items[i]) }
        commands.append(.particles(first..<particles.count))
    }

    // MARK: Quadrics

    /// `gluCylinder`: along +Z from `base` radius at z = 0 to `top` at z = `height`.
    public mutating func cylinder(base: Double, top: Double, height: Double, slices: Int, stacks: Int, inside: Bool = false) {
        let first = primitives.count
        let shape = Quadric.Shape.cylinder(base: base, top: top, height: height, slices: Int32(slices), stacks: Int32(stacks))
        let record = Quadric(shape: shape, inside: inside, transform: transform, color: attributes.color)
        let saved = attributes
        tessellateCylinder(base: base, top: top, height: height, slices: slices, stacks: stacks, inside: inside)
        attributes = saved
        replaceTrailingPrimitiveCommands(from: first, with: .quadric(record, primitives: first..<primitives.count))
    }

    /// `gluDisk`: in the z = 0 plane, facing +Z (−Z when `inside`).
    public mutating func disk(inner: Double, outer: Double, slices: Int, loops: Int, inside: Bool = false) {
        let first = primitives.count
        let shape = Quadric.Shape.disk(inner: inner, outer: outer, slices: Int32(slices), loops: Int32(loops))
        let record = Quadric(shape: shape, inside: inside, transform: transform, color: attributes.color)
        let saved = attributes
        tessellateDisk(inner: inner, outer: outer, slices: slices, loops: loops, inside: inside)
        attributes = saved
        replaceTrailingPrimitiveCommands(from: first, with: .quadric(record, primitives: first..<primitives.count))
    }

    /// `gluSphere` (what `glutSolidSphere` draws): centered at the origin, poles on ±Z.
    public mutating func sphere(radius: Double, slices: Int, stacks: Int, inside: Bool = false) {
        let first = primitives.count
        let shape = Quadric.Shape.sphere(radius: radius, slices: Int32(slices), stacks: Int32(stacks))
        let record = Quadric(shape: shape, inside: inside, transform: transform, color: attributes.color)
        let saved = attributes
        tessellateSphere(radius: radius, slices: slices, stacks: stacks, inside: inside)
        attributes = saved
        replaceTrailingPrimitiveCommands(from: first, with: .quadric(record, primitives: first..<primitives.count))
    }

    /// A quadric's tessellation is one command, not one per primitive. The tessellation leaves
    /// the current attributes as they were, so later primitives see the normal from before the
    /// quadric, not the tessellation's last one.
    private mutating func replaceTrailingPrimitiveCommands(from firstPrimitive: Int, with command: DrawCommand) {
        for _ in firstPrimitive..<primitives.count { commands.removeLast() }
        commands.append(command)
    }
}
