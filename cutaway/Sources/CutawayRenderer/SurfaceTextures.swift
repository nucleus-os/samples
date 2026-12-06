// Surface textures: the reference's 24-bit BMPs (the course library's LoadTexBMP), stored as
// sRGB with a full mip chain generated on the GPU, as renderLoadSurfaceTexture stores them, and
// sampled trilinearly with repeat (the shaders' constexpr samplers).

public import CutawayScene
public import NucleusEngine
internal import Foundation

public enum CutawayRendererError: Error, Sendable, CustomStringConvertible {
    case texture(file: String, problem: String)
    case gpu(GPUError)

    public var description: String {
        switch self {
        case .texture(let file, let problem): "texture \(file): \(problem)"
        case .gpu(let error): "GPU: \(error)"
        }
    }
}

/// Runs a GPU call, reporting its failure as the renderer's.
func gpu<T: ~Copyable>(_ body: () throws(GPUError) -> T) throws(CutawayRendererError) -> T {
    do {
        return try body()
    } catch {
        throw .gpu(error)
    }
}

/// A decoded BMP: RGBA8 texels, rows from the bottom (the file's order, which is GL's).
public struct BMPImage: Sendable {
    public var width: Int
    public var height: Int
    public var rgba: [UInt8]

    /// LoadTexBMP's reading: the header fields at its offsets, uncompressed 24-bit only, and
    /// `3 × width × height` bytes from the pixel offset with no row padding (every texture of the
    /// reference is a power of two at least 4 wide, so GL's 4-byte unpack alignment adds none).
    /// BGR becomes RGB; alpha is opaque.
    public init(file: String, bytes: Span<UInt8>) throws(CutawayRendererError) {
        func fail(_ problem: String) -> CutawayRendererError { .texture(file: file, problem: problem) }
        func u16(_ at: Int) throws(CutawayRendererError) -> Int {
            guard at + 2 <= bytes.count else { throw fail("truncated header") }
            return Int(bytes[at]) | Int(bytes[at + 1]) << 8
        }
        func u32(_ at: Int) throws(CutawayRendererError) -> Int {
            guard at + 4 <= bytes.count else { throw fail("truncated header") }
            return Int(bytes[at]) | Int(bytes[at + 1]) << 8 | Int(bytes[at + 2]) << 16 | Int(bytes[at + 3]) << 24
        }
        let magic = try u16(0)
        guard magic == 0x4D42 else { throw fail("not a BMP") }
        let offset = try u32(10), width = try u32(18), height = try u32(22)
        let planes = try u16(26), bitsPerPixel = try u16(28), compression = try u32(30)
        guard width >= 1, height >= 1, planes == 1, bitsPerPixel == 24, compression == 0 else {
            throw fail("\(width)×\(height), \(planes) planes, \(bitsPerPixel) bits, compression \(compression)")
        }
        let size = 3 * width * height
        guard offset + size <= bytes.count else { throw fail("pixel data truncated") }
        var rgba = [UInt8](repeating: 255, count: 4 * width * height)
        for texel in 0..<(width * height) {
            let source = offset + 3 * texel
            rgba[4 * texel] = bytes[source + 2]
            rgba[4 * texel + 1] = bytes[source + 1]
            rgba[4 * texel + 2] = bytes[source]
        }
        self.width = width
        self.height = height
        self.rgba = rgba
    }
}

/// The surface textures a room names, loaded once each, and the two stand-ins: the reference's
/// `untexturedSurface` (white, which every surface material binds) and an unbound unit (black).
public struct SurfaceTextures: ~Copyable {
    /// The directory the rooms' texture paths are relative to (the reference's toilet/).
    public let root: String
    var textures = UniqueArray<GPUTexture>()
    var index: [TextureName: Int] = [:]
    let white: GPUTexture
    let black: GPUTexture

    public init<Device: GPUDevice & ~Copyable>(root: String, device: inout Device) throws(CutawayRendererError) {
        self.root = root
        let white = try gpu { () throws(GPUError) in
            try Self.solid("untextured_surface", [255, 255, 255, 255], device: &device)
        }
        let black = try gpu { () throws(GPUError) in try Self.solid("unbound_texture", [0, 0, 0, 255], device: &device) }
        self.white = white
        self.black = black
    }

    private static func solid<Device: GPUDevice & ~Copyable>(
        _ label: String, _ texel: [UInt8], device: inout Device
    ) throws(GPUError) -> GPUTexture {
        let texture = try device.makeTexture(TextureDescriptor(
            label, width: 1, height: 1, format: .rgba8Unorm, usage: .sampled, cpuAccess: true))
        device.write(texel.span.bytes, to: texture, slice: 0, mip: 0)
        return texture
    }

    /// The texture a `.texture` command binds: white for the untextured surface, black for an
    /// unbound unit.
    func handle(_ binding: TextureBinding) -> TextureHandle {
        switch binding {
        case .untextured: white.handle
        case .unbound: black.handle
        case .surface(let i): textures[i].handle
        }
    }

    /// Loads `name` unless it is loaded, and returns its slot. Mipmaps are generated in a frame
    /// of their own.
    mutating func load<Device: GPUDevice & ~Copyable>(_ name: TextureName, device: inout Device)
        throws(CutawayRendererError) -> Int
    {
        if let slot = index[name] { return slot }
        let path = root + "/" + name.file
        guard let data = FileManager.default.contents(atPath: path) else {
            throw .texture(file: path, problem: "cannot read the file")
        }
        let bytes = [UInt8](data)
        let image = try BMPImage(file: path, bytes: bytes.span)
        let texture = try gpu { () throws(GPUError) in
            try device.makeTexture(TextureDescriptor(
                name.file, width: image.width, height: image.height, format: .rgba8UnormSrgb,
                usage: [.sampled, .renderTarget], cpuAccess: true,
                mipLevels: TextureDescriptor.fullMipCount(width: image.width, height: image.height)))
        }
        device.write(image.rgba.span.bytes, to: texture, slice: 0, mip: 0)
        let handle = texture.handle
        device.frame { frame in
            frame.compute("cutaway_texture_mips") { pass in pass.generateMipmaps(handle) }
        }
        textures.append(texture)
        index[name] = textures.count - 1
        return textures.count - 1
    }
}

/// What texture unit 0 holds for a draw.
enum TextureBinding: Hashable, Sendable {
    /// `untexturedSurface`, bound by every surface material.
    case untextured
    /// Texture 0: nothing bound.
    case unbound
    /// A loaded surface texture, by its slot in `SurfaceTextures`.
    case surface(Int)
}
