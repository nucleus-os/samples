// The shower figure's mesh (figure_model.c): a triangulated OBJ whose faces share position and
// normal indices (v//vn), loaded as one indexed vertex array.

internal import Foundation

public struct FigureModel: Sendable, Equatable {
    public struct Vertex: Sendable, Equatable, BitwiseCopyable {
        public var position: SIMD3<Float>
        public var normal: SIMD3<Float>

        public init(position: SIMD3<Float>, normal: SIMD3<Float>) {
            self.position = position
            self.normal = normal
        }
    }

    public enum LoadError: Error, Equatable {
        case unreadable(path: String)
        case badVertex(line: String)
        /// Not a triangle with matching `v//vn` indices.
        case badFace(line: String)
        /// Every position needs exactly one normal.
        case normalCountMismatch(positions: Int, normals: Int)
        case indexOutOfRange(UInt32)
    }

    /// In model space.
    public let vertices: [Vertex]
    /// Triangles over `vertices`.
    public let indices: [UInt32]

    /// Loads the OBJ file at `path`.
    public init(contentsOfFile path: String) throws(LoadError) {
        let text: String
        do {
            text = try String(contentsOfFile: path, encoding: .utf8)
        } catch {
            throw .unreadable(path: path)
        }
        try self.init(obj: text)
    }

    /// Parses OBJ text: `v` and `vn` lines in matching order, and `f a//a b//b c//c` faces.
    /// Other lines are ignored.
    public init(obj text: String) throws(LoadError) {
        var positions: [SIMD3<Float>] = [], normals: [SIMD3<Float>] = []
        var indices: [UInt32] = []
        for line in text.split(whereSeparator: \.isNewline) {
            if line.hasPrefix("v ") || line.hasPrefix("vn") {
                let fields = Self.fields(line.dropFirst(2)).prefix(3).compactMap { Float($0) }
                guard fields.count == 3 else { throw .badVertex(line: String(line)) }
                let value = SIMD3(fields[0], fields[1], fields[2])
                if line.hasPrefix("v ") { positions.append(value) } else { normals.append(value) }
            } else if line.hasPrefix("f ") {
                let corners = Self.fields(line.dropFirst(2))
                guard corners.count >= 3 else { throw .badFace(line: String(line)) }
                for corner in corners.prefix(3) {
                    let parts = corner.split(separator: "/", omittingEmptySubsequences: false)
                    guard parts.count == 3, parts[1].isEmpty, let position = UInt32(parts[0]),
                          let normal = UInt32(parts[2]), position == normal, position > 0
                    else { throw .badFace(line: String(line)) }
                    indices.append(position - 1)
                }
            }
        }
        guard positions.count == normals.count, !positions.isEmpty else {
            throw .normalCountMismatch(positions: positions.count, normals: normals.count)
        }
        if let index = indices.first(where: { Int($0) >= positions.count }) { throw .indexOutOfRange(index + 1) }
        vertices = zip(positions, normals).map { Vertex(position: $0, normal: $1) }
        self.indices = indices
    }

    private static func fields(_ text: Substring) -> [Substring] {
        text.split(whereSeparator: { $0 == " " || $0 == "\t" })
    }
}

extension MeshBuilder {
    /// The figure's indexed triangles as one triangle list, each corner with its own normal, in
    /// the current colour and texture coordinate. The
    /// figure draws from its own buffers, so the current normal is left as it was.
    public mutating func figure(_ model: FigureModel) {
        let saved = attributes.normal
        primitive(.triangles) { b in
            for index in model.indices {
                let vertex = model.vertices[Int(index)]
                b.normal(Double(vertex.normal.x), Double(vertex.normal.y), Double(vertex.normal.z))
                b.vertex(Double(vertex.position.x), Double(vertex.position.y), Double(vertex.position.z))
            }
        }
        normal(Double(saved.x), Double(saved.y), Double(saved.z))
    }
}
