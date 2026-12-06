internal import CutawayRenderer
internal import CutawayScene
internal import NucleusEngine
internal import Metal
internal import Nucleus
internal import NucleusFoundation

@main
struct Cutaway: App {
  var body: some Scene {
    WindowGroup("Cutaway") {
      CutawayView()
    }
  }
}

@MainActor
private final class CutawayView: View {
  private let viewport = ExternalImageView()
  private let hud = Label("")
  private var producer: (any ViewportProducer)?
  private let options = CutawayOptions()

  override init() {
    super.init()
    addSubview(viewport)
    if options.showsHUD {
      hud.font = .systemFont(ofSize: 16, weight: .bold)
      hud.isHitTestingEnabled = false
      addSubview(hud)
    }
    requestFrames { [weak self] time in
      self?.render(time.predictedPresentationNanoseconds)
    }
  }

  override func layout() {
    viewport.frame = bounds
    hud.frame = Rect(x: 16, y: 12, width: max(bounds.width - 32, 0), height: 28)
  }

  override var acceptsFirstResponder: Bool { true }

  override func handleEvent(_ event: Event) -> EventHandling {
    guard let producer, let size = viewport.pixelSize else { return super.handleEvent(event) }
    let x = Int(event.location.x * Double(size.width) / max(bounds.width, 1))
    let y = Int(event.location.y * Double(size.height) / max(bounds.height, 1))
    return producer.handle(event, x: x, y: y) ? .handled : super.handleEvent(event)
  }

  private func render(_ nanoseconds: UInt64) {
    guard let device = viewport.metalDevice, let size = viewport.pixelSize,
      size.width > 0, size.height > 0
    else { return }
    do {
      if producer == nil {
        switch options.scene {
        case .bathroom:
          producer = try CutawayProducer(
            room: Bathroom(resources: options.resources), device: device, options: options)
        case .sauna:
          producer = try CutawayProducer(room: Sauna(), device: device, options: options)
        case .kitchen:
          producer = try CutawayProducer(room: Kitchen(), device: device, options: options)
        }
      }
      try producer?.present(on: viewport, size: size, at: nanoseconds)
      if options.showsHUD, let producer, hud.text != producer.hudText {
        hud.text = producer.hudText
      }
    } catch {
      fatalError("Cutaway presentation failed: \(error)")
    }
  }
}

@MainActor
private protocol ViewportProducer {
  var hudText: String { get }
  func handle(_ event: Event, x: Int, y: Int) -> Bool
  func present(
    on viewport: ExternalImageView, size: ExternalImageView.PixelSize, at nanoseconds: UInt64)
    throws
}

@MainActor
private final class CutawayProducer<SceneRoom: Room>: ViewportProducer {
  private var device: MetalDevice
  private var renderer: UnlitRoomRenderer
  private var room: SceneRoom
  private var camera = OrbitCamera()
  private var slots: [Slot] = []
  private var origin: UInt64?
  private var lastTick: UInt64?
  private var presentedSize: ExternalImageView.PixelSize?
  private let options: CutawayOptions

  init(room: SceneRoom, device metal: any MTLDevice, options: CutawayOptions) throws {
    self.options = options
    var device = try MetalDevice(device: metal, shaders: .library(CutawayShaders.url))
    var room = room
    room.enter()
    renderer = try UnlitRoomRenderer(room: room, resources: options.resources, device: &device)
    let environment = room.environment
    camera.setHome(room.home, roomMin: environment.roomMin, roomMax: environment.roomMax)
    camera.reset()
    if let view = options.view {
      camera.setView(
        azimuth: view.azimuth, elevation: view.elevation, zoom: view.zoom, center: view.center)
    }
    if let mouse = options.mouse {
      camera.setPointer(x: mouse.x, y: mouse.y)
    }
    room.setDaylight(options.daylight)
    self.room = room
    self.device = device
  }

  var hudText: String {
    room.status.map { "\(SceneRoom.name)  ·  \($0)" } ?? SceneRoom.name
  }

  func handle(_ event: Event, x: Int, y: Int) -> Bool {
    switch event.type {
    case .pointerEntered: camera.pointerEntered()
    case .pointerExited: camera.pointerExited()
    case .pointerMoved: camera.pointerMoved(x: x, y: y)
    case .pointerDown:
      let shift = event.modifierFlags.contains(.shift)
      if event.button == .left { camera.leftButtonDown(x: x, y: y, shift: shift) }
      if event.button == .right { camera.rightButtonDown(x: x, y: y, shift: shift) }
    case .pointerUp, .pointerCancelled:
      if event.button == .left { _ = camera.leftButtonUp(x: x, y: y) }
    case .pointerDragged: camera.pointerDragged(x: x, y: y)
    case .scrollWheel:
      camera.pointerMoved(x: x, y: y)
      camera.scroll(deltaY: event.scrollDeltaY, precise: event.hasPreciseScrollingDeltas)
    case .magnify:
      camera.pointerMoved(x: x, y: y)
      camera.magnify(by: event.magnification)
    case .keyDown, .keyUp:
      let down = event.type == .keyDown
      switch event.keyCode {
      case .leftArrow: camera.arrowKey(.left, isDown: down)
      case .rightArrow: camera.arrowKey(.right, isDown: down)
      case .upArrow: camera.arrowKey(.up, isDown: down)
      case .downArrow: camera.arrowKey(.down, isDown: down)
      default:
        guard let key = event.characters?.first else { return false }
        if down && !event.isARepeat {
          switch key.lowercased() {
          case "o":
            camera.overhead()
            return true
          case "0":
            camera.reset()
            return true
          default: break
          }
        }
        let time = Double(lastTick ?? 0) / 60
        if down { room.keyDown(key, time: time) } else { room.keyUp(key, time: time) }
      }
    default: return false
    }
    return true
  }

  func present(
    on viewport: ExternalImageView, size: ExternalImageView.PixelSize, at nanoseconds: UInt64
  ) throws {
    let origin = origin ?? nanoseconds
    self.origin = origin
    let tick = min((nanoseconds - origin) / 16_666_667, options.frames ?? .max)
    guard tick != lastTick || size != presentedSize else { return }

    slots.removeAll { $0.available && $0.size != size }
    let slot: Slot
    if let available = slots.first(where: { $0.available && $0.size == size }) {
      slot = available
    } else {
      guard slots.count < 3 else { return }
      slot = try Slot(size: size, device: &device)
      slots.append(slot)
    }

    camera.resize(width: size.width, height: size.height)
    let next = lastTick.map { $0 + 1 } ?? 0
    if next <= tick {
      for step in next...tick {
        let time = Double(step) / 60
        room.beginFrame(time: time)
        _ = room.update(dt: 1.0 / 60, time: time)
        _ = camera.update(dt: 1.0 / 60)
      }
    }
    let target = RenderPassDescriptor(
      width: size.width, height: size.height,
      colors: [ColorAttachment(slot.color.handle, load: .clear(SIMD4(0.025, 0.025, 0.025, 1)))],
      depth: DepthAttachment(slot.depth.handle, clear: 1, store: false))
    try renderer.draw(room: room, camera: camera, target: target, device: &device)
    let ready = slot.release + 1
    let release = ready + 1
    device.signalPresentationReady(slot.event, value: ready)
    try viewport.present(
      MetalImageFrame(
        texture: device.presentationTexture(slot.color), event: slot.event,
        readyValue: ready, releaseValue: release))
    slot.release = release
    lastTick = tick
    presentedSize = size
  }

  private final class Slot {
    let size: ExternalImageView.PixelSize
    let color: GPUTexture
    let depth: GPUTexture
    let event: any MTLSharedEvent
    var release: UInt64 = 0

    var available: Bool { event.signaledValue >= release }

    init(size: ExternalImageView.PixelSize, device: inout MetalDevice) throws {
      guard let event = device.device.makeSharedEvent() else {
        throw GPUError.allocationFailed(label: "Cutaway presentation event", bytes: 0)
      }
      self.event = event
      self.size = size
      color = try device.makeTexture(
        TextureDescriptor(
          "cutaway_viewport", width: size.width, height: size.height,
          format: .bgra8UnormSrgb, usage: [.renderTarget, .sampled]))
      depth = try device.makeTexture(
        TextureDescriptor(
          "cutaway_viewport_depth", width: size.width, height: size.height,
          format: .depth32Float, usage: .renderTarget))
    }
  }
}

private struct CutawayOptions {
  enum RoomChoice: String {
    case bathroom, sauna, kitchen
  }

  struct CameraView {
    let azimuth: Double
    let elevation: Double
    let zoom: Double
    let center: Vec3?
  }

  var scene = RoomChoice.sauna
  var resources = CutawayAssets.root
  var frames: UInt64?
  var view: CameraView?
  var mouse: (x: Int, y: Int)?
  var daylight = false
  var showsHUD = true

  init() {
    var arguments = CommandLine.arguments.dropFirst().makeIterator()
    while let argument = arguments.next() {
      switch argument {
      case "--scene":
        guard let value = arguments.next().flatMap(RoomChoice.init(rawValue:)) else {
          fatalError("--scene requires bathroom, sauna, or kitchen")
        }
        scene = value
      case "--resources":
        guard let value = arguments.next() else { fatalError("--resources requires a directory") }
        resources = value
      case "--frames":
        guard let value = arguments.next().flatMap(UInt64.init) else {
          fatalError("--frames requires a nonnegative frame count")
        }
        frames = value
      case "--view":
        let fields = arguments.next()?.split(separator: ",", omittingEmptySubsequences: false) ?? []
        let values = fields.compactMap { Double($0) }
        guard values.count == 3 || values.count == 6, values.count == fields.count,
          values.allSatisfy(\.isFinite), values[2] > 0
        else { fatalError("--view requires azimuth,elevation,zoom[,x,y,z]") }
        view = CameraView(
          azimuth: values[0], elevation: values[1], zoom: values[2],
          center: values.count == 6 ? Vec3(values[3], values[4], values[5]) : nil)
      case "--mouse":
        let fields = arguments.next()?.split(separator: ",", omittingEmptySubsequences: false) ?? []
        guard fields.count == 2, let x = Int(fields[0]), let y = Int(fields[1]) else {
          fatalError("--mouse requires x,y in window pixels")
        }
        mouse = (x, y)
      case "--day":
        daylight = true
      case "--no-hud":
        showsHUD = false
      default:
        fatalError("Unsupported Cutaway argument: \(argument)")
      }
    }
  }
}
