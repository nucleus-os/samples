// What a scene object's drawing consists of, in order: primitives and quadrics, and the
// material, texture and state changes between them (render.h, geometry.h). The renderer turns
// a command list into draws.

/// Surface finishes (render.h's SurfaceMaterial; raw values are the reference's).
public enum SurfaceMaterial: Int32, Sendable, CaseIterable {
    case porcelain, steel, marble, wood, matte, emissive, probeMarble, unlit
}

/// Water surface kinds (render.h's WaterSurface).
public enum WaterSurface: Int32, Sendable, CaseIterable {
    case pool, film, stream, sinkPool, showerFloor
}

/// How the vertices of one primitive connect (the GL begin modes the scene uses).
public enum PrimitiveMode: Sendable, CaseIterable {
    case triangles, triangleStrip, triangleFan, quads, quadStrip
}

/// Fixed-function switches the scene modules toggle.
public enum Capability: Sendable, CaseIterable {
    case texture2D, cullFace, lighting, blend
}

/// Fixed-function material values scene modules set, front and back.
public enum MaterialParameter: Sendable, Equatable {
    case emission(SIMD4<Float>)
    case specular(SIMD4<Float>)
    case shininess(Float)
}

/// A surface texture, by the file it loads from (as the reference names it).
public struct TextureName: Hashable, Sendable, ExpressibleByStringLiteral {
    public let file: String
    public init(_ file: String) { self.file = file }
    public init(stringLiteral file: String) { self.file = file }
}

/// The tile shader's parameters (renderBeginTile).
public struct TileParameters: Sendable, Equatable {
    public var floor: Bool
    public var join: Vec3
    public var floorTilesPerSide: Int32
}

/// A GLU quadric, kept as its parameters and world transform; `MeshBuilder` also tessellates it
/// as GLU does.
public struct Quadric: Sendable, Equatable {
    public enum Shape: Sendable, Equatable {
        case cylinder(base: Double, top: Double, height: Double, slices: Int32, stacks: Int32)
        case disk(inner: Double, outer: Double, slices: Int32, loops: Int32)
        /// `glutSolidSphere`'s `gluSphere`.
        case sphere(radius: Double, slices: Int32, stacks: Int32)
    }
    public var shape: Shape
    /// Normals point inward (GLU_INSIDE).
    public var inside: Bool
    /// The builder's transform when it was drawn.
    public var transform: Transform
    /// The current color when it was drawn.
    public var color: SIMD4<Float>
}

/// A shape of a pool's outline (water_mesh.h's WaterFootprint).
public struct WaterFootprint: Sendable, Equatable {
    public var centerX, centerZ, radiusX, radiusZ: Double
    /// 2 or less: an ellipse; above 2 a superellipse whose corners square up as it grows.
    public var squareness: Double
    public var yawDegrees: Double

    public init(centerX: Double, centerZ: Double, radiusX: Double, radiusZ: Double, squareness: Double, yawDegrees: Double) {
        self.centerX = centerX
        self.centerZ = centerZ
        self.radiusX = radiusX
        self.radiusZ = radiusZ
        self.squareness = squareness
        self.yawDegrees = yawDegrees
    }
}

/// One corner of a world-space particle (render.h's RenderParticle), expanded toward the
/// camera by the particle shader. Corner: −1…1 across, −1…1 along, half width, half length.
public struct Particle: Sendable, Equatable, BitwiseCopyable {
    public var position: SIMD3<Float>
    public var axis: SIMD3<Float>
    public var corner: SIMD4<Float>
    public var data: SIMD4<Float>
    public var color: SIMD4<Float>

    public init(position: SIMD3<Float>, axis: SIMD3<Float>, corner: SIMD4<Float>, data: SIMD4<Float>, color: SIMD4<Float>) {
        self.position = position
        self.axis = axis
        self.corner = corner
        self.data = data
        self.color = color
    }
}

/// One step of an object's drawing, or of a room's translucent layers.
public enum DrawCommand: Sendable, Equatable {
    /// `MeshBuilder.primitives[index]`.
    case primitive(Int)
    /// A quadric, and the primitives of its tessellation (`MeshBuilder.primitives[range]`).
    case quadric(Quadric, primitives: Range<Int>)
    case surfaceMaterial(SurfaceMaterial)
    case tile(TileParameters)
    case endMaterial
    /// Binds a 2D texture, or unbinds with nil.
    case texture(TextureName?)
    case capability(Capability, enabled: Bool)
    case depthMask(Bool)
    case cullBackFaces
    case material(MaterialParameter)

    // Translucent layers (render_layers.c).
    case blendOver
    case water(WaterSurface)
    case pool(WaterSurface, level: Double, footprint: WaterFootprint)
    case showerGlass(bottom: Double, top: Double, time: Double, spray: SIMD4<Float>)
    case showerFloor(time: Double, rain: SIMD4<Float>, drain: SIMD3<Float>, flow: Double)
    case showerRain(time: Double, flow: Double)
    case steam(time: Double, opacity: Double)
    case waterEnd
    case layerEnd
    /// `MeshBuilder.particles[range]`.
    case particles(Range<Int>)
}

/// One vertex as the GPU takes it: in the builder's space, its normal unit length.
public struct MeshVertex: Sendable, Equatable, BitwiseCopyable {
    public var position: SIMD3<Float>
    public var normal: SIMD3<Float>
    public var color: SIMD4<Float>
    public var texCoord: SIMD2<Float>
}

/// One begin…end of vertices.
public struct MeshPrimitive: Sendable, Equatable {
    public var mode: PrimitiveMode
    /// `MeshBuilder.vertices[vertices]`.
    public var vertices: Range<Int>
    /// The builder's transform while the primitive was drawn: the reference draws its vertices
    /// in these local coordinates under the modelview, so the shaders' local position (the
    /// tiles' joints) and the model frame (brushed steel's grain) come from it.
    public var transform: Transform
}
