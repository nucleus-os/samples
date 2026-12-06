// A room's opaque objects on the GPU, drawn the way the reference's recordings replay them.
//
// - Static objects draw once into one vertex and index buffer, in object order: the reference's
//   scenery recording. Their vertices are in world space.
// - Objects drawn each pass (movable, dynamic-material and own-buffer ones: render.c's
//   `drawnEachPass`) follow, each with its own buffers, in object order. A movable object's
//   vertices are in its own space; its draws run under its current placement.
// - Each object's command list is replayed through the GL state it changes (program, material,
//   tile, texture unit 0, emission), cutting it into runs of one state. A run's material lives in
//   the group's material table, which each vertex indexes, so a run spans material changes and
//   breaks only where the pipeline or the texture changes.

public import CutawayScene
public import CutawayShaderTypes
public import NucleusEngine

/// A pass of the bake, and which objects it draws (render.c's `objectInPass`).
public enum BakePass: Sendable, Equatable {
    case shadow(light: Int)
    case irradiance
    case roomProbe
    case localProbe

    func includes(flags: ObjectFlags, noShadowFrom: LightMask) -> Bool {
        if flags.contains(.pickOnly) { return false }
        switch self {
        case .roomProbe: return !flags.contains(.notInRoomProbe)
        case .localProbe: return !flags.contains(.notInLocalProbe)
        case .shadow(let light): return !noShadowFrom.contains(LightMask(light: light))
        case .irradiance: return true
        }
    }
}

/// The program a run draws with when the pass shades (passes that don't keep their own).
enum Program: Hashable, Sendable {
    /// reflective.frag.
    case reflective
    /// tiles.frag.
    case tiles
    /// No material: fixed-function lighting. The shadow pass draws these (its program stays bound
    /// through material calls); the shading passes leave them out and count them.
    case fixedFunction
}

/// One run of an object's drawing in one GL state.
struct DrawRun: Sendable {
    var program: Program
    var texture: TextureBinding
    var firstIndex: Int
    var indexCount: Int
    var flags: ObjectFlags
    var noShadowFrom: LightMask
}

/// The GL state an object's commands change, carried from command to command.
struct DrawState {
    var program = Program.fixedFunction
    var finish = SurfaceMaterial.matte
    var tile: TileParameters?
    var texture = TextureBinding.untextured
    /// gl_FrontMaterial.emission (GL's default is black).
    var emission = SIMD4<Float>(0, 0, 0, 1)
}

/// Geometry on the CPU, before upload: vertices, triangle indices, materials and runs.
struct MeshData {
    var vertices: [CutawayVertex] = []
    var indices: [UInt32] = []
    var materials: [CutawayMaterial] = []
    var materialIndex: [MaterialKey: UInt32] = [:]
    var runs: [DrawRun] = []
    /// Primitives drawn with no material (fixed-function lighting), which the shading passes
    /// leave out.
    var fixedFunctionPrimitives = 0

    struct MaterialKey: Hashable {
        var finish: Int32
        var floorTile: Bool
        var floorTilesPerSide: Int32
        var junction: SIMD3<Float>
        var emission: SIMD4<Float>
    }

    mutating func material(for state: DrawState) -> UInt32 {
        let tile = state.program == .tiles ? state.tile : nil
        let key = MaterialKey(
            finish: tile == nil ? state.finish.rawValue : -1, floorTile: tile?.floor ?? false,
            floorTilesPerSide: tile?.floorTilesPerSide ?? 0,
            junction: tile.map { SIMD3(Float($0.join.x), Float($0.join.y), Float($0.join.z)) } ?? .zero,
            emission: state.emission)
        if let index = materialIndex[key] { return index }
        var m = CutawayMaterial()
        m.emission = key.emission
        m.junction = SIMD4(key.junction, 0)
        m.finish = key.finish
        m.floorTile = key.floorTile ? 1 : 0
        m.floorTilesPerSide = Float(key.floorTilesPerSide)
        materials.append(m)
        let index = UInt32(materials.count - 1)
        materialIndex[key] = index
        return index
    }

    /// Appends one object's drawing: its commands replayed through `state`, which starts each
    /// object as the reference's material calls leave it.
    mutating func append<Device: GPUDevice & ~Copyable>(
        _ builder: borrowing MeshBuilder, flags: ObjectFlags, noShadowFrom: LightMask, textures: inout SurfaceTextures,
        device: inout Device
    ) throws(CutawayRendererError) {
        // Each primitive's first index in `builder.indices`.
        var firstIndex: [Int] = []
        firstIndex.reserveCapacity(builder.primitives.count + 1)
        var total = 0
        for i in 0..<builder.primitives.count {
            firstIndex.append(total)
            let primitive = builder.primitives[i]
            total += triangleIndexCount(primitive.mode, primitive.vertices.count)
        }
        firstIndex.append(total)
        precondition(total == builder.indices.count, "primitive index ranges disagree with the builder's triangulation")

        var state = DrawState()
        for c in 0..<builder.commands.count {
            switch builder.commands[c] {
            case .surfaceMaterial(let finish):
                state.program = .reflective
                state.finish = finish
                state.texture = .untextured
            case .tile(let parameters):
                state.program = .tiles
                state.tile = parameters
            case .endMaterial:
                state.program = .fixedFunction
            case .texture(let name):
                if let name {
                    state.texture = .surface(try textures.load(name, device: &device))
                } else {
                    state.texture = .unbound
                }
            case .material(.emission(let emission)):
                state.emission = emission
            case .primitive(let p):
                appendPrimitive(builder, p, firstIndex: firstIndex, state: state, flags: flags, noShadowFrom: noShadowFrom)
            case .quadric(_, let primitives):
                for p in primitives {
                    appendPrimitive(builder, p, firstIndex: firstIndex, state: state, flags: flags, noShadowFrom: noShadowFrom)
                }
            default:
                // Specular and shininess feed only fixed-function lighting; texture enables,
                // lighting and culling switches don't reach the shaders, and the opaque objects
                // change no blending or depth writes.
                break
            }
        }
    }

    private mutating func appendPrimitive(
        _ builder: borrowing MeshBuilder, _ p: Int, firstIndex: [Int], state: DrawState, flags: ObjectFlags,
        noShadowFrom: LightMask
    ) {
        if state.program == .fixedFunction { fixedFunctionPrimitives += 1 }
        let primitive = builder.primitives[p]
        let material = material(for: state)
        let t = primitive.transform
        let inverse = AffineInverse(t)
        let brush = SIMD4<Float>(Float(t[0, 1]), Float(t[1, 1]), Float(t[2, 1]), 0)
        let across = SIMD4<Float>(Float(t[0, 0]), Float(t[1, 0]), Float(t[2, 0]), 0)
        let base = vertices.count
        for v in primitive.vertices {
            let source = builder.vertices[v]
            let world = Vec3(Double(source.position.x), Double(source.position.y), Double(source.position.z))
            let local = inverse.point(world)
            var vertex = CutawayVertex()
            vertex.position = SIMD4(source.position, 1)
            vertex.normal = SIMD4(source.normal, 0)
            vertex.color = source.color
            vertex.local = SIMD4(Float(local.x), Float(local.y), Float(local.z), 1)
            vertex.brush = brush
            vertex.across = across
            vertex.texCoord = source.texCoord
            vertex.material = material
            vertices.append(vertex)
        }
        let first = indices.count
        let offset = base - primitive.vertices.lowerBound
        for i in firstIndex[p]..<firstIndex[p + 1] {
            indices.append(UInt32(Int(builder.indices[i]) + offset))
        }
        let count = indices.count - first
        guard count > 0 else { return }
        if var last = runs.last, last.program == state.program, last.texture == state.texture, last.flags == flags,
           last.noShadowFrom == noShadowFrom, last.firstIndex + last.indexCount == first
        {
            last.indexCount += count
            runs[runs.count - 1] = last
        } else {
            runs.append(DrawRun(
                program: state.program, texture: state.texture, firstIndex: first, indexCount: count, flags: flags,
                noShadowFrom: noShadowFrom))
        }
    }
}

/// Indices `MeshBuilder` triangulates a primitive of `count` vertices into.
func triangleIndexCount(_ mode: PrimitiveMode, _ count: Int) -> Int {
    switch mode {
    case .triangles: count / 3 * 3
    case .triangleStrip, .triangleFan: count >= 3 ? 3 * (count - 2) : 0
    case .quads: count / 4 * 6
    case .quadStrip: count >= 4 ? (count - 2) / 2 * 6 : 0
    }
}

/// The inverse of an affine transform, for the local coordinates of a world point.
struct AffineInverse {
    var rows: (Vec3, Vec3, Vec3)
    var translation: Vec3

    init(_ t: Transform) {
        let a = t[0, 0], b = t[0, 1], c = t[0, 2]
        let d = t[1, 0], e = t[1, 1], f = t[1, 2]
        let g = t[2, 0], h = t[2, 1], i = t[2, 2]
        let det = a * (e * i - f * h) - b * (d * i - f * g) + c * (d * h - e * g)
        rows = (Vec3((e * i - f * h) / det, (c * h - b * i) / det, (b * f - c * e) / det),
                Vec3((f * g - d * i) / det, (a * i - c * g) / det, (c * d - a * f) / det),
                Vec3((d * h - e * g) / det, (b * g - a * h) / det, (a * e - b * d) / det))
        translation = Vec3(t[0, 3], t[1, 3], t[2, 3])
    }

    func point(_ p: Vec3) -> Vec3 {
        let q = p - translation
        return Vec3(dot(rows.0, q), dot(rows.1, q), dot(rows.2, q))
    }
}

/// One group of draws on the GPU: its buffers, its runs, and the placement it draws under.
struct MeshGroup: ~Copyable {
    let vertices: GPUBuffer
    let indices: GPUBuffer
    let materials: GPUBuffer
    let runs: [DrawRun]
    /// The movable object's index, whose placement the group draws under; nil for world-space
    /// groups.
    let movable: Int?

    init<Device: GPUDevice & ~Copyable>(
        _ label: String, _ data: MeshData, movable: Int?, device: inout Device
    ) throws(CutawayRendererError) {
        let vertices = try gpu { () throws(GPUError) in
            try device.makeBuffer(BufferDescriptor(
                label + "_vertices", size: max(data.vertices.count, 1) * MemoryLayout<CutawayVertex>.stride))
        }
        let indices = try gpu { () throws(GPUError) in
            try device.makeBuffer(BufferDescriptor(
                label + "_indices", size: max(data.indices.count, 1) * MemoryLayout<UInt32>.stride))
        }
        let materials = try gpu { () throws(GPUError) in
            try device.makeBuffer(BufferDescriptor(
                label + "_materials", size: max(data.materials.count, 1) * MemoryLayout<CutawayMaterial>.stride))
        }
        device.write(data.vertices.span, to: vertices, offset: 0)
        device.write(data.indices.span, to: indices, offset: 0)
        device.write(data.materials.span, to: materials, offset: 0)
        self.vertices = vertices
        self.indices = indices
        self.materials = materials
        runs = data.runs
        self.movable = movable
    }
}

/// A room's opaque objects on the GPU.
struct SceneGeometry: ~Copyable {
    /// The static objects, then one group per object drawn each pass, in object order.
    var groups = UniqueArray<MeshGroup>()
    /// For each object drawn each pass: its group index and whether its drawing follows the
    /// room's state.
    var eachPass: [(object: Int, group: Int, dynamic: Bool)] = []
    /// The vertex attributes each object starts from: GL's current normal, colour and texture
    /// coordinate, carried from one object's drawing into the next.
    var startAttributes: [VertexAttributes] = []
    var fixedFunctionPrimitives = 0

    init() {}

    /// Builds every object of `room`.
    mutating func load<R: Room, Device: GPUDevice & ~Copyable>(
        _ room: R, textures: inout SurfaceTextures, device: inout Device
    ) throws(CutawayRendererError) {
        groups = UniqueArray()
        eachPass = []
        startAttributes = []
        var scenery = MeshData()
        var attributes = VertexAttributes()
        var separate: [(object: Int, data: MeshData, movable: Bool, dynamic: Bool)] = []
        for (index, object) in R.Object.allCases.enumerated() {
            startAttributes.append(attributes)
            var builder = MeshBuilder(attributes: attributes)
            room.draw(object, into: &builder)
            attributes = builder.attributes
            let flags = object.flags
            if object.isMovable || !flags.isDisjoint(with: [.ownBuffers, .dynamicMaterial]) {
                var data = MeshData()
                try data.append(builder, flags: flags, noShadowFrom: object.noShadowFrom, textures: &textures,
                                device: &device)
                separate.append((index, data, object.isMovable, flags.contains(.dynamicMaterial)))
            } else {
                try scenery.append(builder, flags: flags, noShadowFrom: object.noShadowFrom, textures: &textures,
                                   device: &device)
            }
        }
        fixedFunctionPrimitives = scenery.fixedFunctionPrimitives
        groups.append(try MeshGroup("\(R.id)_scenery", scenery, movable: nil, device: &device))
        for entry in separate {
            fixedFunctionPrimitives += entry.data.fixedFunctionPrimitives
            eachPass.append((entry.object, groups.count, entry.dynamic))
            groups.append(try MeshGroup(
                "\(R.id)_object_\(entry.object)", entry.data, movable: entry.movable ? entry.object : nil, device: &device))
        }
    }

    /// Redraws the dynamic-material objects from the room's current state (lamps switched on or
    /// off, windows by day or night).
    mutating func refreshDynamicObjects<R: Room, Device: GPUDevice & ~Copyable>(
        _ room: R, textures: inout SurfaceTextures, device: inout Device
    ) throws(CutawayRendererError) {
        let objects = Array(R.Object.allCases)
        for entry in eachPass where entry.dynamic {
            let object = objects[entry.object]
            var builder = MeshBuilder(attributes: startAttributes[entry.object])
            room.draw(object, into: &builder)
            var data = MeshData()
            try data.append(builder, flags: object.flags, noShadowFrom: object.noShadowFrom, textures: &textures,
                            device: &device)
            groups[entry.group] = try MeshGroup(
                "\(R.id)_object_\(entry.object)", data, movable: object.isMovable ? entry.object : nil, device: &device)
        }
    }
}
