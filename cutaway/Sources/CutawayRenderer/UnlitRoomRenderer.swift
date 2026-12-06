public import CutawayScene
internal import CutawayShaderTypes
public import NucleusEngine

/// The interactive viewport's geometry pass. Uses the same uploaded room
/// groups and vertex transforms as the material and bake passes.
public struct UnlitRoomRenderer: ~Copyable {
  private var geometry: SceneGeometry
  private var textures: SurfaceTextures
  private let pipeline: RenderPipeline

  public init<R: Room, Device: GPUDevice & ~Copyable>(
    room: R, resources: String, device: inout Device
  ) throws(CutawayRendererError) {
    var textures = try SurfaceTextures(root: resources, device: &device)
    var geometry = SceneGeometry()
    try geometry.load(room, textures: &textures, device: &device)
    pipeline = try gpu { () throws(GPUError) in
      try device.makeRenderPipeline(
        RenderPipelineDescriptor(
          "cutaway_unlit", vertexEntry: "cutaway_material_vertex",
          fragmentEntry: "cutaway_unlit", colorFormats: [.bgra8UnormSrgb],
          depthStencil: DepthStencilState(compare: .less, write: true)))
    }
    self.textures = textures
    self.geometry = geometry
  }

  public mutating func draw<R: Room, Device: GPUDevice & ~Copyable>(
    room: R, camera: OrbitCamera, target: RenderPassDescriptor, device: inout Device
  ) throws(CutawayRendererError) {
    try geometry.refreshDynamicObjects(room, textures: &textures, device: &device)
    let projection = GLMatrix(camera.projection)
    let view = GLMatrix(camera.view)
    let objects = Array(R.Object.allCases)
    let stride = ((MemoryLayout<CutawayTransform>.stride + 255) / 256) * 256
    let transforms = try gpu { () throws(GPUError) in
      try device.makeBuffer(
        BufferDescriptor(
          "cutaway_view_transforms", size: max(geometry.groups.count, 1) * stride))
    }
    for index in 0..<geometry.groups.count {
      let model =
        geometry.groups[index].movable.map { GLMatrix(room.placement(of: objects[$0])) }
        ?? .identity
      let transform = (view * model).transform(projection: projection)
      device.write([transform].span, to: transforms, offset: index * stride)
    }
    device.frame { frame in
      frame.render("cutaway_unlit", target) { encoder in
        encoder.setFrontFace(.clockwise)
        for index in 0..<geometry.groups.count {
          let vertices = geometry.groups[index].vertices.handle
          let indices = geometry.groups[index].indices.handle
          let runs = geometry.groups[index].runs
          var arguments = ArgumentTable()
          arguments.setBuffer(vertices, at: Int(CUTAWAY_BUFFER_VERTICES))
          arguments.setBuffer(
            transforms.handle, offset: index * stride, at: Int(CUTAWAY_BUFFER_TRANSFORM))
          for run in runs {
            encoder.drawIndexed(
              pipeline.handle, geometry: arguments, fragment: ArgumentTable(),
              indices: indices, indexType: .uint32,
              indexCount: run.indexCount, firstIndex: run.firstIndex)
          }
        }
      }
    }
  }
}
