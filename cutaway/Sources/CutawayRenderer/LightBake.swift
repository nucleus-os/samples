// The light bake (render_light.c): a distance cube per light, the indirect light grid with its
// bounces, and the room's and local reflection probes, prefiltered, rendered pass for pass as
// the original project renders them, and read back for the renderer's light data.
//
// One bake per room load and one per relight (refreshLightBake), in the reference's order:
// shadows (on load, and whenever a movable object has moved since they were drawn), the grid's
// first capture and two relit bounces, the room probe, then the local probe, which already
// reflects the room probe.

public import CutawayScene
internal import CutawayShaderTypes
public import NucleusEngine

/// What one bake produced: the grid after each bounce, the shadow distances and the probes.
public struct BakeResult: Sendable {
    /// The grid after each bounce, as uploaded.
    public var irradiance: [IrradianceBounce]
    /// SHADOW_RANGE's value (before "%.4f"): half again the room's diagonal.
    public var shadowRange: Double
    public var shadowSize: Int
    /// Per light, its six faces' RGBA8 texels, face after face (rows from the bottom).
    public var shadows: [[UInt8]]
    /// The room probe, then the local one: per level, per face, RGBA texels (rows from the
    /// bottom), as glGetTexImage reads the half floats.
    public var probes: [[[Float]]]
}

/// The bake's fixed sizes (render_light.c).
public enum BakeSizes {
    public static let shadow = 512
    public static let probe = 256
    public static let probeLevels = 6
    /// The capture cube's full mip chain, which glGenerateMipmap fills.
    static let captureLevels = 9
}

/// The pipelines of the bake's passes.
struct BakePipelines: ~Copyable {
    let shadow: RenderPipeline
    let reflectiveCapture: RenderPipeline
    let tilesCapture: RenderPipeline
    let reflective: RenderPipeline
    let tiles: RenderPipeline
    let relight: RenderPipeline
    let prefilter: RenderPipeline

    init<Device: GPUDevice & ~Copyable>(device: inout Device) throws(GPUError) {
        let depth = DepthStencilState(compare: .less, write: true)
        let capture: [TextureFormat] = [.rgba16Float, .rgba16Float, .rgba16Float, .rgba16Float]
        let shadow = try device.makeRenderPipeline(RenderPipelineDescriptor(
            "cutaway_shadow", vertexEntry: "cutaway_material_vertex", fragmentEntry: "cutaway_shadow_distance",
            colorFormats: [.rgba8Unorm], depthStencil: depth))
        let reflectiveCapture = try device.makeRenderPipeline(RenderPipelineDescriptor(
            "cutaway_reflective_capture", vertexEntry: "cutaway_material_vertex",
            fragmentEntry: "cutaway_reflective_capture", colorFormats: capture, depthStencil: depth))
        let tilesCapture = try device.makeRenderPipeline(RenderPipelineDescriptor(
            "cutaway_tiles_capture", vertexEntry: "cutaway_material_vertex", fragmentEntry: "cutaway_tiles_capture",
            colorFormats: capture, depthStencil: depth))
        let reflective = try device.makeRenderPipeline(RenderPipelineDescriptor(
            "cutaway_reflective", vertexEntry: "cutaway_material_vertex", fragmentEntry: "cutaway_reflective",
            colorFormats: [.rgba16Float], depthStencil: depth))
        let tiles = try device.makeRenderPipeline(RenderPipelineDescriptor(
            "cutaway_tiles", vertexEntry: "cutaway_material_vertex", fragmentEntry: "cutaway_tiles",
            colorFormats: [.rgba16Float], depthStencil: depth))
        let relight = try device.makeRenderPipeline(RenderPipelineDescriptor(
            "cutaway_irradiance_relight", vertexEntry: "cutaway_screen_vertex",
            fragmentEntry: "cutaway_irradiance_relight", colorFormats: [.rgba16Float]))
        let prefilter = try device.makeRenderPipeline(RenderPipelineDescriptor(
            "cutaway_probe_prefilter", vertexEntry: "cutaway_screen_vertex", fragmentEntry: "cutaway_probe_prefilter",
            colorFormats: [.rgba16Float]))
        self.shadow = shadow
        self.reflectiveCapture = reflectiveCapture
        self.tilesCapture = tilesCapture
        self.reflective = reflective
        self.tiles = tiles
        self.relight = relight
        self.prefilter = prefilter
    }
}

/// A cube texture with a 2D view of every face at every level, for rendering into it.
struct CubeTarget: ~Copyable {
    let cube: GPUTexture
    /// level × 6 + face.
    let faces: UniqueArray<GPUTexture>
    let size: Int
    let levels: Int

    init<Device: GPUDevice & ~Copyable>(
        _ label: String, size: Int, levels: Int, viewLevels: Int, format: TextureFormat, device: inout Device
    ) throws(GPUError) {
        let cube = try device.makeTexture(.cube(label, size: size, mipLevels: levels, format: format,
                                                usage: [.renderTarget, .sampled]))
        var faces = UniqueArray<GPUTexture>()
        for level in 0..<viewLevels {
            for face in 0..<6 { faces.append(try device.makeView(of: cube, slice: face, mip: level)) }
        }
        self.cube = cube
        self.faces = faces
        self.size = size
        self.levels = levels
    }

    func face(_ face: Int, level: Int = 0) -> TextureHandle { faces[level * 6 + face].handle }
}

/// Where each pass's views sit in the uniform buffer: views first, then each view's group
/// transforms, both in 256-byte slots.
struct UniformLayout {
    static let slot = 256
    static let viewSlots = (MemoryLayout<CutawayView>.stride + slot - 1) / slot
    static let shadowViews = 0
    static let irradianceViews = 6 * Int(CUTAWAY_MAX_LIGHTS)
    static let roomProbeViews = irradianceViews + 540
    static let localProbeViews = roomProbeViews + 6
    static let viewCount = localProbeViews + 6
    let groups: Int

    func view(_ index: Int) -> Int { index * Self.viewSlots * Self.slot }
    func transform(view index: Int, group: Int) -> Int {
        (Self.viewCount * Self.viewSlots + index * groups + group) * Self.slot
    }
    var size: Int { (Self.viewCount * Self.viewSlots + Self.viewCount * groups) * Self.slot }
}

/// Renders a room's light bake.
public struct LightBaker<Device: GPUDevice & ~Copyable>: ~Copyable {
    let pipelines: BakePipelines
    var textures: SurfaceTextures
    var geometry: SceneGeometry
    let lightCount: Int
    let grid: IrradianceGrid
    /// sceneReach: the room's diagonal.
    let reach: Double
    let shadowRange: Double
    /// SHADOW_RANGE as the shaders read it: printed with "%.4f".
    let shadowRangeDefine: Float

    let shadowCubes: UniqueArray<CubeTarget>
    let shadowDepth: GPUTexture
    /// The placements the shadows were drawn under; nil until they are.
    var shadowPlacements: [GLMatrix]?

    let layers: UniqueArray<GPUTexture>
    let layerDepth: GPUTexture
    let relit: GPUTexture
    let volumes: UniqueArray<GPUTexture>

    let capture: CubeTarget
    let captureDepth: GPUTexture
    let roomProbe: CubeTarget
    let localProbe: CubeTarget
    /// A black 1×1 cube that stands in for the probes before they are captured, and for the
    /// shadow units of lights the room doesn't have.
    let emptyProbe: GPUTexture

    let uniforms: GPUBuffer
    let layout: UniformLayout
    let parameters: GPUBuffer
    let readback: GPUBuffer

    /// Primitives the rooms draw outside any material (fixed-function lighting): drawn into the
    /// shadows, left out of the shading passes.
    public var fixedFunctionPrimitives: Int { geometry.fixedFunctionPrimitives }

    /// A positive value as the shaders' "%.4f" define spells it, read back as a float.
    static func printed(_ value: Double) -> Float {
        let tenThousandths = Int((value * 10000).rounded(.toNearestOrEven))
        let fraction = String(tenThousandths % 10000)
        return Float("\(tenThousandths / 10000)." + String(repeating: "0", count: 4 - fraction.count) + fraction)!
    }

    // MARK: Bake

    /// bakeSceneLighting on the first call, refreshLightBake after: the room as it stands.
    public mutating func bake<R: Room>(_ room: R, device: inout Device) throws(CutawayRendererError) -> BakeResult {
        let placements = R.Object.allCases.map { $0.isMovable ? GLMatrix(room.placement(of: $0)) : .identity }
        try geometry.refreshDynamicObjects(room, textures: &textures, device: &device)
        if shadowPlacements != placements {
            drawShadows(room, placements: placements, device: &device)
            shadowPlacements = placements
        }
        let irradiance = captureIrradiance(room, placements: placements, device: &device)
        captureProbe(room, placements: placements, local: false, device: &device)
        captureProbe(room, placements: placements, local: true, device: &device)
        device.waitIdle()
        return BakeResult(
            irradiance: irradiance, shadowRange: shadowRange, shadowSize: BakeSizes.shadow,
            shadows: readShadows(device: &device), probes: [readProbe(local: false, device: &device),
                                                            readProbe(local: true, device: &device)])
    }

    /// The shadow cubes alone, drawn for the room as it stands (drawLightShadows), in the 'H'
    /// record's encoding.
    public mutating func bakeShadows<R: Room>(_ room: R, device: inout Device) throws(CutawayRendererError) -> [[UInt8]] {
        let placements = R.Object.allCases.map { $0.isMovable ? GLMatrix(room.placement(of: $0)) : .identity }
        try geometry.refreshDynamicObjects(room, textures: &textures, device: &device)
        drawShadows(room, placements: placements, device: &device)
        shadowPlacements = placements
        device.waitIdle()
        return readShadows(device: &device)
    }

    // MARK: Views

    /// The uniforms a pass reads under `view`: updateMaterialView, placeLights,
    /// setLightUniforms, setReflectionBounds, setIndirectUniforms, the bake switches and the
    /// shader defines.
    func viewUniforms<R: Room>(_ room: R, view: GLMatrix, irradianceCapture: Bool) -> CutawayView {
        var v = CutawayView()
        v.viewToWorld = (SIMD4(view[0, 0], view[0, 1], view[0, 2], 0), SIMD4(view[1, 0], view[1, 1], view[1, 2], 0),
                         SIMD4(view[2, 0], view[2, 1], view[2, 2], 0))
        var camera = SIMD4<Float>(0, 0, 0, 0)
        for row in 0..<3 {
            // −(view[4·row]·view[12] + view[4·row+1]·view[13] + view[4·row+2]·view[14])
            var sum = view[0, row] * view[0, 3]
            sum = sum.addingProduct(view[1, row], view[1, 3])
            sum = sum.addingProduct(view[2, row], view[2, 3])
            camera[row] = -sum
        }
        v.cameraWorld = camera
        v.indirectScale = SIMD4(grid.scale, 0)
        v.indirectOffset = SIMD4(grid.offset, 0)
        let environment = room.environment
        v.roomProbeCenter = SIMD4(environment.roomProbeCenter, 0)
        v.localProbeCenter = SIMD4(environment.localProbeCenter, 0)
        v.roomMin = SIMD4(environment.roomMin, 0)
        v.roomMax = SIMD4(environment.roomMax, 0)
        if let f = environment.frostedEnclosure { v.frostedEnclosure = SIMD4(f.left, f.front, f.bottom, f.top) }
        if let d = room.doorway { v.frostedDoorway = SIMD4(d.left, d.right, d.open, 0) }
        v.occlusionViewport = .zero
        v.orthographic = 0
        v.irradianceCapture = irradianceCapture ? 1 : 0
        v.glossy = 0
        v.emissionScale = 0
        v.shadowRange = shadowRangeDefine
        v.lightCount = Int32(lightCount)
        let lights = room.lights
        func light(_ i: Int) -> CutawayLight {
            guard i < lights.count else { return CutawayLight() }
            let l = lights[i]
            var out = CutawayLight()
            out.eyePosition = SIMD4(view.point(l.position), 1)
            out.diffuse = SIMD4(l.diffuse, 1)
            out.specular = SIMD4(l.specular, 1)
            out.world = SIMD4(l.position, 1)
            out.inward = SIMD4(l.inward, 0)
            out.stretchAxis = SIMD4(l.stretchAxis, 0)
            out.shape = SIMD4(l.shadowSearch, l.radius, l.stretch, l.frosted ? 1 : 0)
            out.aperture = l.aperture
            out.attenuation = SIMD4(l.linear, l.quadratic, 0, 0)
            return out
        }
        v.lights = (light(0), light(1), light(2), light(3), light(4), light(5))
        return v
    }

    /// Writes view `index`'s uniforms and its groups' transforms.
    func writeView<R: Room>(
        _ room: R, index: Int, view: GLMatrix, projection: GLMatrix, placements: [GLMatrix], irradianceCapture: Bool,
        device: inout Device
    ) {
        let uniforms = viewUniforms(room, view: view, irradianceCapture: irradianceCapture)
        device.write([uniforms].span, to: self.uniforms, offset: layout.view(index))
        var transforms: [CutawayTransform] = []
        transforms.reserveCapacity(geometry.groups.count)
        for g in 0..<geometry.groups.count {
            let modelView = geometry.groups[g].movable.map { view * placements[$0] } ?? view
            transforms.append(modelView.transform(projection: projection))
        }
        // Transforms sit one per 256-byte slot.
        for (g, t) in transforms.enumerated() {
            device.write([t].span, to: self.uniforms, offset: layout.transform(view: index, group: g))
        }
    }

    // MARK: Drawing

    /// The probes bound to the room and local probe units while a pass draws.
    enum ProbeBinding { case empty, roomProbe }

    /// drawSceneGeometry: every group's runs that `pass` draws, under view `index`.
    func drawScene(
        _ encoder: inout RenderEncoder<Device>, pass: BakePass, view index: Int, probes: ProbeBinding
    ) {
        var fragment = ArgumentTable()
        fragment.setBuffer(uniforms.handle, offset: layout.view(index), at: Int(CUTAWAY_BUFFER_VIEW))
        let shading: Bool
        switch pass {
        case .shadow: shading = false
        default: shading = true
        }
        if shading {
            let probe = probes == .empty ? emptyProbe.handle : roomProbe.cube.handle
            fragment.setTexture(probe, at: Int(CUTAWAY_TEXTURE_ROOM_PROBE))
            fragment.setTexture(probe, at: Int(CUTAWAY_TEXTURE_LOCAL_PROBE))
            fragment.setTexture(textures.white.handle, at: Int(CUTAWAY_TEXTURE_OCCLUSION))
            for channel in 0..<3 { fragment.setTexture(volumes[channel].handle, at: Int(CUTAWAY_TEXTURE_INDIRECT) + channel) }
            for light in 0..<Int(CUTAWAY_MAX_LIGHTS) {
                fragment.setTexture(light < lightCount ? shadowCubes[light].cube.handle : emptyProbe.handle,
                                    at: Int(CUTAWAY_TEXTURE_LIGHT_SHADOWS) + light)
            }
        }
        for g in 0..<geometry.groups.count {
            let vertices = geometry.groups[g].vertices.handle, indices = geometry.groups[g].indices.handle
            let materials = geometry.groups[g].materials.handle, runs = geometry.groups[g].runs
            var geometryTable = ArgumentTable()
            geometryTable.setBuffer(vertices, at: Int(CUTAWAY_BUFFER_VERTICES))
            geometryTable.setBuffer(uniforms.handle, offset: layout.transform(view: index, group: g),
                                    at: Int(CUTAWAY_BUFFER_TRANSFORM))
            var groupFragment = fragment
            groupFragment.setBuffer(materials, at: Int(CUTAWAY_BUFFER_MATERIALS))
            for run in runs where pass.includes(flags: run.flags, noShadowFrom: run.noShadowFrom) {
                let pipeline: RenderPipelineHandle
                switch (pass, run.program) {
                case (.shadow, _): pipeline = pipelines.shadow.handle
                case (_, .fixedFunction): continue
                case (.irradiance, .reflective): pipeline = pipelines.reflectiveCapture.handle
                case (.irradiance, .tiles): pipeline = pipelines.tilesCapture.handle
                case (_, .reflective): pipeline = pipelines.reflective.handle
                case (_, .tiles): pipeline = pipelines.tiles.handle
                }
                var runFragment = groupFragment
                if shading { runFragment.setTexture(textures.handle(run.texture), at: Int(CUTAWAY_TEXTURE_MATERIAL)) }
                encoder.drawIndexed(
                    pipeline, geometry: geometryTable, fragment: runFragment, indices: indices,
                    indexType: .uint32, indexCount: run.indexCount, firstIndex: run.firstIndex)
            }
        }
    }

    // MARK: Shadows

    /// drawLightShadows: six faces per light, distance from the light in two bytes.
    mutating func drawShadows<R: Room>(_ room: R, placements: [GLMatrix], device: inout Device) {
        let projection = GLMatrix.perspective(fovy: 90, aspect: 1, near: 0.05, far: shadowRange)
        let lights = room.lights
        for light in 0..<lightCount {
            for face in CubeFace.allCases {
                writeView(room, index: UniformLayout.shadowViews + light * 6 + face.rawValue,
                          view: face.view(from: lights[light].position), projection: projection, placements: placements,
                          irradianceCapture: false, device: &device)
            }
        }
        device.frame { frame in
            for light in 0..<lightCount {
                for face in 0..<6 {
                    let target = RenderPassDescriptor(
                        width: BakeSizes.shadow, height: BakeSizes.shadow,
                        colors: [ColorAttachment(shadowCubes[light].face(face), load: .clear(SIMD4(1, 1, 1, 1)))],
                        depth: DepthAttachment(shadowDepth.handle, clear: 1, store: false))
                    frame.render("cutaway_light_shadow", target) { encoder in
                        encoder.setFrontFace(.clockwise)
                        drawScene(&encoder, pass: .shadow(light: light), view: light * 6 + face, probes: .empty)
                    }
                }
            }
        }
    }

    // MARK: Irradiance

    /// captureIrradiance: the grid's probe views, drawn once under direct light into one atlas,
    /// projected; then two bounces relit from the recorded views.
    mutating func captureIrradiance<R: Room>(
        _ room: R, placements: [GLMatrix], device: inout Device
    ) -> [IrradianceBounce] {
        var channels = [Float](repeating: 0, count: 3 * 4 * grid.probeCount)
        uploadIndirect(channels, device: &device)
        let projection = GLMatrix.perspective(fovy: 90, aspect: 1, near: 0.02, far: 2 * reach)
        for probe in 0..<grid.probeCount {
            let center = grid.center(probe)
            for face in CubeFace.allCases {
                writeView(room, index: UniformLayout.irradianceViews + 6 * probe + face.rawValue,
                          view: face.view(from: center), projection: projection, placements: placements,
                          irradianceCapture: true, device: &device)
            }
        }
        var relight = CutawayRelight()
        relight.indirectScale = SIMD4(grid.scale, 0)
        relight.indirectOffset = SIMD4(grid.offset, 0)
        device.write([relight].span, to: parameters, offset: 0)

        let open = room.environment.openSideLight
        let grid = self.grid
        device.frame { frame in
            let target = RenderPassDescriptor(
                width: grid.atlasWidth, height: grid.atlasHeight,
                colors: [ColorAttachment(layers[0].handle, load: .clear(SIMD4(open, 1))),
                         ColorAttachment(layers[1].handle, load: .clear(.zero)),
                         ColorAttachment(layers[2].handle, load: .clear(.zero)),
                         ColorAttachment(layers[3].handle, load: .clear(.zero))],
                depth: DepthAttachment(layerDepth.handle, clear: 1, store: false))
            frame.render("cutaway_irradiance_views", target) { encoder in
                encoder.setFrontFace(.clockwise)
                for tile in 0..<grid.tiles {
                    let (x, y) = grid.tileOrigin(tile)
                    encoder.setViewport(x: x, y: y, width: IrradianceGrid.faceSize, height: IrradianceGrid.faceSize)
                    drawScene(&encoder, pass: .irradiance, view: UniformLayout.irradianceViews + tile, probes: .empty)
                }
            }
            frame.compute("cutaway_irradiance_readback") { pass in
                pass.copy(layers[0].handle, region: TextureRegion(x: 0, y: 0, width: grid.atlasWidth, height: grid.atlasHeight),
                          to: readback.handle)
            }
        }
        var bounces: [IrradianceBounce] = []
        for bounce in 0..<IrradianceGrid.bounces {
            if bounce > 0 {
                device.frame { frame in
                    let target = RenderPassDescriptor(
                        width: grid.atlasWidth, height: grid.atlasHeight,
                        colors: [ColorAttachment(relit.handle, load: .dontCare)])
                    frame.render("cutaway_irradiance_relight", target) { encoder in
                        var fragment = ArgumentTable()
                        fragment.setBuffer(parameters.handle, at: Int(CUTAWAY_BUFFER_PARAMETERS))
                        for layer in 0..<4 { fragment.setTexture(layers[layer].handle, at: layer) }
                        for channel in 0..<3 {
                            fragment.setTexture(volumes[channel].handle, at: Int(CUTAWAY_TEXTURE_INDIRECT) + channel)
                        }
                        encoder.draw(pipelines.relight.handle, geometry: ArgumentTable(), fragment: fragment, vertexCount: 6)
                    }
                    frame.compute("cutaway_irradiance_readback") { pass in
                        pass.copy(relit.handle, region: TextureRegion(x: 0, y: 0, width: grid.atlasWidth, height: grid.atlasHeight),
                                  to: readback.handle)
                    }
                }
            }
            device.waitIdle()
            let atlas = readHalfFloats(count: 4 * grid.atlasWidth * grid.atlasHeight, device: &device)
            channels = grid.project(atlas: atlas)
            uploadIndirect(channels, device: &device)
            bounces.append(IrradianceBounce(bounce: bounce, grid: grid, coefficients: channels))
        }
        return bounces
    }

    /// uploadIndirect: per channel, the probes' four values as half floats.
    func uploadIndirect(_ channels: [Float], device: inout Device) {
        let probes = grid.probeCount
        for channel in 0..<3 {
            var half = [Float16](repeating: 0, count: 4 * probes)
            for i in 0..<(4 * probes) { half[i] = Float16(channels[4 * probes * channel + i]) }
            device.write(half.span.bytes, to: volumes[channel], slice: 0, mip: 0)
        }
    }

    func readHalfFloats(count: Int, device: inout Device) -> [Float] {
        var half = [Float16](repeating: 0, count: count)
        var span = half.mutableSpan
        device.read(readback, offset: 0, into: &span)
        return half.map(Float.init)
    }

    // MARK: Reflection probes

    /// captureReflectionProbe: the opaque room around a probe center, mipmapped, then
    /// prefiltered into the room or local probe.
    mutating func captureProbe<R: Room>(_ room: R, placements: [GLMatrix], local: Bool, device: inout Device) {
        let environment = room.environment
        let center = local ? environment.localProbeCenter : environment.roomProbeCenter
        let base = local ? UniformLayout.localProbeViews : UniformLayout.roomProbeViews
        let projection = GLMatrix.perspective(fovy: 90, aspect: 1, near: 0.05, far: 3 * reach)
        for face in CubeFace.allCases {
            writeView(room, index: base + face.rawValue, view: face.view(from: center), projection: projection,
                      placements: placements, irradianceCapture: false, device: &device)
        }
        for level in 0..<BakeSizes.probeLevels {
            for face in CubeFace.allCases {
                var p = CutawayPrefilter()
                p.forward = SIMD4(face.forward, 0)
                p.right = SIMD4(face.right, 0)
                p.up = SIMD4(face.up, 0)
                p.roughness = Float(level) / Float(BakeSizes.probeLevels - 1)
                p.sourceSize = Float(BakeSizes.probe)
                device.write([p].span, to: parameters, offset: (1 + level * 6 + face.rawValue) * UniformLayout.slot)
            }
        }
        let clear = SIMD4(environment.openReflectionColor, 1)
        let pass: BakePass = local ? .localProbe : .roomProbe
        device.frame { frame in
            for face in 0..<6 {
                let target = RenderPassDescriptor(
                    width: BakeSizes.probe, height: BakeSizes.probe,
                    colors: [ColorAttachment(capture.face(face), load: .clear(clear))],
                    depth: DepthAttachment(captureDepth.handle, clear: 1, store: false))
                frame.render("cutaway_probe_capture", target) { encoder in
                    encoder.setFrontFace(.clockwise)
                    drawScene(&encoder, pass: pass, view: base + face, probes: local ? .roomProbe : .empty)
                }
            }
            let source = capture.cube.handle
            frame.compute("cutaway_probe_mips") { pass in pass.generateMipmaps(source) }
            for level in 0..<BakeSizes.probeLevels {
                let size = BakeSizes.probe >> level
                for face in 0..<6 {
                    let destination = local ? localProbe.face(face, level: level) : roomProbe.face(face, level: level)
                    let target = RenderPassDescriptor(
                        width: size, height: size, colors: [ColorAttachment(destination, load: .dontCare)])
                    frame.render("cutaway_probe_prefilter", target) { encoder in
                        var fragment = ArgumentTable()
                        fragment.setBuffer(parameters.handle, offset: (1 + level * 6 + face) * UniformLayout.slot,
                                           at: Int(CUTAWAY_BUFFER_PARAMETERS))
                        fragment.setTexture(source, at: 0)
                        encoder.draw(pipelines.prefilter.handle, geometry: ArgumentTable(), fragment: fragment, vertexCount: 6)
                    }
                }
            }
        }
        // The prefilter parameters and the capture cube are reused by the next probe.
        device.waitIdle()
    }

    // MARK: Readback

    func readShadows(device: inout Device) -> [[UInt8]] {
        let faceBytes = BakeSizes.shadow * BakeSizes.shadow * 4
        var out: [[UInt8]] = []
        for light in 0..<lightCount {
            device.frame { frame in
                frame.compute("cutaway_shadow_readback") { pass in
                    for face in 0..<6 {
                        pass.copy(shadowCubes[light].cube.handle, slice: face, mip: 0,
                                  region: TextureRegion(x: 0, y: 0, width: BakeSizes.shadow, height: BakeSizes.shadow),
                                  to: readback.handle, offset: face * faceBytes)
                    }
                }
            }
            device.waitIdle()
            var bytes = [UInt8](repeating: 0, count: 6 * faceBytes)
            var span = bytes.mutableSpan
            device.read(readback, offset: 0, into: &span)
            out.append(bytes)
        }
        return out
    }

    func readProbe(local: Bool, device: inout Device) -> [[Float]] {
        let cube = local ? localProbe.cube.handle : roomProbe.cube.handle
        var offsets: [Int] = []
        var total = 0
        for level in 0..<BakeSizes.probeLevels {
            let size = BakeSizes.probe >> level
            for _ in 0..<6 {
                offsets.append(total)
                total += size * size * 8
            }
        }
        device.frame { frame in
            frame.compute("cutaway_probe_readback") { pass in
                for level in 0..<BakeSizes.probeLevels {
                    let size = BakeSizes.probe >> level
                    for face in 0..<6 {
                        pass.copy(cube, slice: face, mip: level, region: TextureRegion(x: 0, y: 0, width: size, height: size),
                                  to: readback.handle, offset: offsets[level * 6 + face])
                    }
                }
            }
        }
        device.waitIdle()
        let all = readHalfFloats(count: total / 2, device: &device)
        var faces: [[Float]] = []
        for level in 0..<BakeSizes.probeLevels {
            let size = BakeSizes.probe >> level
            for face in 0..<6 {
                let start = offsets[level * 6 + face] / 2
                faces.append(Array(all[start..<(start + 4 * size * size)]))
            }
        }
        return faces
    }
}

extension LightBaker where Device: ~Copyable {
    /// Uploads `room`'s objects and textures (surface textures relative to `resources`, the
    /// reference's toilet/ directory) and makes the bake's targets.
    public init<R: Room>(_ room: R, resources: String, device: inout Device) throws(CutawayRendererError) {
        let environment = room.environment
        let lightCount = room.lights.count
        precondition(lightCount <= Int(CUTAWAY_MAX_LIGHTS), "at most \(CUTAWAY_MAX_LIGHTS) lights")
        var reach = 0.0
        for axis in 0..<3 {
            let span = environment.roomMax[axis] - environment.roomMin[axis]
            reach += Double(span * span)
        }
        reach = reach.squareRoot()
        let shadowRange = 1.5 * reach
        let grid = IrradianceGrid(roomMin: environment.roomMin, roomMax: environment.roomMax)
        precondition(grid.tiles <= 540, "the uniform layout holds 90 grid probes")

        var textures = try SurfaceTextures(root: resources, device: &device)
        let pipelines = try gpu { () throws(GPUError) in try BakePipelines(device: &device) }
        var shadowCubes = UniqueArray<CubeTarget>()
        for light in 0..<lightCount {
            shadowCubes.append(try gpu { () throws(GPUError) in
                try CubeTarget("cutaway_shadow_\(light)", size: BakeSizes.shadow, levels: 1, viewLevels: 1,
                               format: .rgba8Unorm, device: &device)
            })
        }
        let shadowDepth = try gpu { () throws(GPUError) in
            try device.makeTexture(TextureDescriptor(
                "cutaway_shadow_depth", width: BakeSizes.shadow, height: BakeSizes.shadow, format: .depth32Float,
                usage: .renderTarget))
        }
        var layers = UniqueArray<GPUTexture>()
        for name in ["light", "albedo", "position", "normal"] {
            layers.append(try gpu { () throws(GPUError) in
                try device.makeTexture(TextureDescriptor(
                    "cutaway_probe_views_\(name)", width: grid.atlasWidth, height: grid.atlasHeight,
                    format: .rgba16Float, usage: [.renderTarget, .sampled]))
            })
        }
        let layerDepth = try gpu { () throws(GPUError) in
            try device.makeTexture(TextureDescriptor(
                "cutaway_probe_views_depth", width: grid.atlasWidth, height: grid.atlasHeight, format: .depth32Float,
                usage: .renderTarget))
        }
        let relit = try gpu { () throws(GPUError) in
            try device.makeTexture(TextureDescriptor(
                "cutaway_probe_views_relit", width: grid.atlasWidth, height: grid.atlasHeight, format: .rgba16Float,
                usage: [.renderTarget, .sampled]))
        }
        var volumes = UniqueArray<GPUTexture>()
        for channel in ["red", "green", "blue"] {
            volumes.append(try gpu { () throws(GPUError) in
                try device.makeTexture(TextureDescriptor(
                    "cutaway_indirect_\(channel)", dimension: .d3, width: Int(grid.counts.x), height: Int(grid.counts.y),
                    depth: Int(grid.counts.z), format: .rgba16Float, usage: .sampled, cpuAccess: true))
            })
        }

        let capture = try gpu { () throws(GPUError) in
            try CubeTarget("cutaway_probe_capture", size: BakeSizes.probe, levels: BakeSizes.captureLevels,
                           viewLevels: 1, format: .rgba16Float, device: &device)
        }
        let captureDepth = try gpu { () throws(GPUError) in
            try device.makeTexture(TextureDescriptor(
                "cutaway_probe_capture_depth", width: BakeSizes.probe, height: BakeSizes.probe, format: .depth32Float,
                usage: .renderTarget))
        }
        let roomProbe = try gpu { () throws(GPUError) in
            try CubeTarget("cutaway_room_probe", size: BakeSizes.probe, levels: BakeSizes.probeLevels,
                           viewLevels: BakeSizes.probeLevels, format: .rgba16Float, device: &device)
        }
        let localProbe = try gpu { () throws(GPUError) in
            try CubeTarget("cutaway_local_probe", size: BakeSizes.probe, levels: BakeSizes.probeLevels,
                           viewLevels: BakeSizes.probeLevels, format: .rgba16Float, device: &device)
        }
        var empty = TextureDescriptor.cube("cutaway_empty_probe", size: 1, format: .rgba16Float, usage: .sampled)
        empty.cpuAccess = true
        let emptyProbe = try gpu { () throws(GPUError) in try device.makeTexture(empty) }
        let black: [Float16] = [0, 0, 0, 1]
        for face in 0..<6 { device.write(black.span.bytes, to: emptyProbe, slice: face, mip: 0) }

        let parameters = try gpu { () throws(GPUError) in
            try device.makeBuffer(BufferDescriptor(
                "cutaway_bake_parameters", size: (1 + 6 * BakeSizes.probeLevels) * UniformLayout.slot))
        }
        let shadowBytes = 6 * BakeSizes.shadow * BakeSizes.shadow * 4
        let atlasBytes = grid.atlasWidth * grid.atlasHeight * 8
        var probeBytes = 0
        for level in 0..<BakeSizes.probeLevels {
            probeBytes += 6 * (BakeSizes.probe >> level) * (BakeSizes.probe >> level) * 8
        }
        let readbackBytes = max(shadowBytes, atlasBytes, probeBytes)
        let readback = try gpu { () throws(GPUError) in
            try device.makeBuffer(BufferDescriptor("cutaway_bake_readback", size: readbackBytes, usage: .readback))
        }
        var geometry = SceneGeometry()
        try geometry.load(room, textures: &textures, device: &device)
        let layout = UniformLayout(groups: geometry.groups.count)
        let uniforms = try gpu { () throws(GPUError) in
            try device.makeBuffer(BufferDescriptor("cutaway_bake_uniforms", size: layout.size))
        }
        self.init(
            pipelines: pipelines, textures: textures, geometry: geometry, lightCount: lightCount, grid: grid, reach: reach,
            shadowRange: shadowRange, shadowRangeDefine: Self.printed(shadowRange), shadowCubes: shadowCubes,
            shadowDepth: shadowDepth, layers: layers, layerDepth: layerDepth, relit: relit, volumes: volumes,
            capture: capture, captureDepth: captureDepth, roomProbe: roomProbe, localProbe: localProbe,
            emptyProbe: emptyProbe, uniforms: uniforms, layout: layout, parameters: parameters, readback: readback)
    }
}
