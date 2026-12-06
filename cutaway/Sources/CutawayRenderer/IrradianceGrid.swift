// The indirect light grid (render_light.c's captureIrradiance and projectIrradiance): where its
// probes sit, how its probe views tile the atlas, and the CPU projection of those views onto
// each probe's mean and gradient, with stuck probes repaired from their neighbours.
//
// The arithmetic is the reference's, operation for operation: Float where it uses GLfloat (with
// the fused multiply-adds its -O3 build contracts), Double where it uses double.


#if canImport(Darwin)
internal import Darwin
#else
internal import Glibc
#endif

/// The grid's placement in the room and its probe views' atlas.
public struct IrradianceGrid: Sendable, Equatable {
    /// Probes are at most this far apart across the floor, and `spacingUp` in height.
    static let spacing = 2.7
    static let spacingUp = 4.0
    /// Texels across one face of a probe view.
    public static let faceSize = 24
    public static let bounces = 3

    public var counts: SIMD3<Int32>
    /// Texture coordinates of a world point: world × scale + offset.
    public var scale: SIMD3<Float>
    public var offset: SIMD3<Float>
    public var origin: SIMD3<Float>
    public var step: SIMD3<Float>

    public var probeCount: Int { Int(counts.x) * Int(counts.y) * Int(counts.z) }
    /// Six faces per probe, as tiles of one atlas.
    public var tiles: Int { 6 * probeCount }
    public var columns: Int { Int(ceil(Double(tiles).squareRoot())) }
    public var rows: Int { (tiles + columns - 1) / columns }
    public var atlasWidth: Int { columns * Self.faceSize }
    public var atlasHeight: Int { rows * Self.faceSize }

    /// Probes sit a little inside the room's walls and floor, with texel centers on them.
    public init(roomMin: SIMD3<Float>, roomMax: SIMD3<Float>) {
        let margin: Float = 0.35
        var counts = SIMD3<Int32>.zero, scale = SIMD3<Float>.zero, offset = SIMD3<Float>.zero
        var origin = SIMD3<Float>.zero, step = SIMD3<Float>.zero
        for axis in 0..<3 {
            let span = roomMax[axis] - roomMin[axis] - 2 * margin
            let count = 1 + Int32(ceil(Double(span) / (axis == 1 ? Self.spacingUp : Self.spacing)))
            counts[axis] = count
            origin[axis] = roomMin[axis] + margin
            step[axis] = span / Float(count - 1)
            scale[axis] = 1 / (step[axis] * Float(count))
            // 0.5 / count − origin × scale, fused as the reference's build fuses it.
            offset[axis] = (0.5 / Float(count)).addingProduct(-origin[axis], scale[axis])
        }
        self.counts = counts
        self.scale = scale
        self.offset = offset
        self.origin = origin
        self.step = step
    }

    /// Probe `probe`'s place (x fastest): origin + index × step, fused.
    public func center(_ probe: Int) -> SIMD3<Float> {
        let index = SIMD3(probe % Int(counts.x), probe / Int(counts.x) % Int(counts.y),
                          probe / (Int(counts.x) * Int(counts.y)))
        return SIMD3(origin.x.addingProduct(Float(index.x), step.x), origin.y.addingProduct(Float(index.y), step.y),
                     origin.z.addingProduct(Float(index.z), step.z))
    }

    /// Tile `tile`'s lower-left texel in the atlas (rows from the bottom).
    public func tileOrigin(_ tile: Int) -> (x: Int, y: Int) {
        ((tile % columns) * Self.faceSize, (tile / columns) * Self.faceSize)
    }
}

/// One bounce of the grid as it is uploaded: per channel (red, green,
/// blue), per probe (x fastest), the mean and the gradient x, y, z.
public struct IrradianceBounce: Sendable {
    public var bounce: Int
    public var grid: IrradianceGrid
    public var coefficients: [Float]
}

/// The world direction and solid angle of a probe view's texel.
struct CubeTexel {
    var direction: SIMD3<Float>
    var solidAngle: Float

    /// Every texel of the six faces, [face][y][x] with rows running upward, matching the views
    /// `CubeFace.view` renders.
    static let all: [CubeTexel] = {
        let n = IrradianceGrid.faceSize
        var texels: [CubeTexel] = []
        texels.reserveCapacity(6 * n * n)
        for face in CubeFace.allCases {
            let f = face.forward, u = face.up, r = face.right
            for y in 0..<n {
                for x in 0..<n {
                    let s = 2.0 * (Double(x) + 0.5) / Double(n) - 1, t = 2.0 * (Double(y) + 0.5) / Double(n) - 1
                    let length = (1 + s * s + t * t).squareRoot()
                    var direction = SIMD3<Float>.zero
                    for axis in 0..<3 {
                        direction[axis] = Float((s * Double(r[axis]) + t * Double(u[axis]) + Double(f[axis])) / length)
                    }
                    texels.append(CubeTexel(
                        direction: direction, solidAngle: Float(4.0 / Double(n * n) / (length * length * length))))
                }
            }
        }
        return texels
    }()
}

extension IrradianceGrid {
    /// projectIrradiance: each probe's six tiles of `atlas` (RGBA, rows from the bottom) onto
    /// the mean and the directional gradient of the light around it. Probes that see many
    /// surfaces from behind (alpha < 0.5) are inside an object; they borrow from valid
    /// neighbours, spreading outward until every probe has light.
    func project(atlas: [Float]) -> [Float] {
        let n = Self.faceSize, probes = probeCount, width = atlasWidth
        let texels = CubeTexel.all
        var channels = [Float](repeating: 0, count: 3 * 4 * probes)
        var valid = [Bool](repeating: false, count: probes)
        var filled = [Bool](repeating: false, count: probes)
        for probe in 0..<probes {
            var sum = [Double](repeating: 0, count: 12)
            var behind = 0.0, total = 0.0
            for face in 0..<6 {
                let (left, bottom) = tileOrigin(6 * probe + face)
                for y in 0..<n {
                    for x in 0..<n {
                        let pixel = 4 * ((bottom + y) * width + left + x)
                        let texel = texels[(face * n + y) * n + x]
                        total += Double(texel.solidAngle)
                        if atlas[pixel + 3] < 0.5 {
                            behind += Double(texel.solidAngle)
                            continue
                        }
                        for channel in 0..<3 {
                            let light = Double(atlas[pixel + channel] * texel.solidAngle)
                            sum[4 * channel] += light
                            // sum += light × direction, fused as the reference's build fuses it.
                            for axis in 0..<3 {
                                sum[4 * channel + 1 + axis].addProduct(light, Double(texel.direction[axis]))
                            }
                        }
                    }
                }
            }
            valid[probe] = behind < 0.05 * total
            for channel in 0..<3 {
                let out = 4 * (probes * channel + probe)
                channels[out] = Float(sum[4 * channel] / (4 * Double.pi))
                for axis in 0..<3 { channels[out + 1 + axis] = Float(sum[4 * channel + 1 + axis] / (2 * Double.pi)) }
            }
        }

        let countX = Int(counts.x), countY = Int(counts.y), countZ = Int(counts.z)
        var spreading = true
        while spreading {
            spreading = false
            for probe in 0..<probes {
                filled[probe] = false
                if valid[probe] { continue }
                let px = probe % countX, py = probe / countX % countY, pz = probe / (countX * countY)
                var sum = [Double](repeating: 0, count: 12)
                var count = 0
                for dz in -1...1 {
                    for dy in -1...1 {
                        for dx in -1...1 {
                            let x = px + dx, y = py + dy, z = pz + dz
                            if x < 0 || y < 0 || z < 0 || x >= countX || y >= countY || z >= countZ { continue }
                            let neighbour = x + countX * (y + countY * z)
                            if !valid[neighbour] { continue }
                            for channel in 0..<3 {
                                for k in 0..<4 { sum[4 * channel + k] += Double(channels[4 * (probes * channel + neighbour) + k]) }
                            }
                            count += 1
                        }
                    }
                }
                if count == 0 { continue }
                for channel in 0..<3 {
                    for k in 0..<4 { channels[4 * (probes * channel + probe) + k] = Float(sum[4 * channel + k] / Double(count)) }
                }
                filled[probe] = true
                spreading = true
            }
            for probe in 0..<probes { valid[probe] = valid[probe] || filled[probe] }
        }
        return channels
    }
}
