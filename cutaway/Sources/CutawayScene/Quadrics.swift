// GLU's quadric tessellation (SGI GLU, libutil/quad.c, GLU_FILL with GLU_SMOOTH normals and no
// texture coordinates), which the reference's cylinders and disks draw through. Its caches
// are Float, as GLU's are.

#if canImport(Darwin)
internal import Darwin
#else
internal import Glibc
#endif

extension MeshBuilder {
    /// GLU caps slices at its cache size.
    private static let cacheSize = 240

    mutating func tessellateCylinder(base: Double, top: Double, height: Double, slices: Int, stacks: Int, inside: Bool) {
        let slices = min(slices, Self.cacheSize - 1)
        guard slices >= 2, stacks >= 1, base >= 0, top >= 0, height >= 0 else { return }
        let deltaRadius = Float(base - top)
        let length = (deltaRadius * deltaRadius + Float(height) * Float(height)).squareRoot()
        guard length != 0 else { return }
        let zNormal = deltaRadius / length
        let xyNormalRatio = Float(height) / length
        var sinCache = [Float](repeating: 0, count: slices + 1), cosCache = sinCache
        var sinCache2 = sinCache, cosCache2 = sinCache
        for i in 0..<slices {
            let angle = Float(2 * Double.pi * Double(i) / Double(slices))
            let sign: Float = inside ? -1 : 1
            sinCache2[i] = sign * xyNormalRatio * Float(sin(Double(angle)))
            cosCache2[i] = sign * xyNormalRatio * Float(cos(Double(angle)))
            sinCache[i] = Float(sin(Double(angle)))
            cosCache[i] = Float(cos(Double(angle)))
        }
        sinCache[slices] = sinCache[0]
        cosCache[slices] = cosCache[0]
        sinCache2[slices] = sinCache2[0]
        cosCache2[slices] = cosCache2[0]

        for j in 0..<stacks {
            let zLow = Float(Double(j) * height / Double(stacks))
            let zHigh = Float(Double(j + 1) * height / Double(stacks))
            let radiusLow = Float(base - Double(deltaRadius) * Double(Float(j) / Float(stacks)))
            let radiusHigh = Float(base - Double(deltaRadius) * Double(Float(j + 1) / Float(stacks)))
            primitive(.quadStrip) { b in
                for i in 0...slices {
                    b.normal(Double(sinCache2[i]), Double(cosCache2[i]), Double(zNormal))
                    let low = Vec3(Double(radiusLow * sinCache[i]), Double(radiusLow * cosCache[i]), Double(zLow))
                    let high = Vec3(Double(radiusHigh * sinCache[i]), Double(radiusHigh * cosCache[i]), Double(zHigh))
                    if inside {
                        b.vertex(high)
                        b.vertex(low)
                    } else {
                        b.vertex(low)
                        b.vertex(high)
                    }
                }
            }
        }
    }

    mutating func tessellateDisk(inner: Double, outer: Double, slices: Int, loops: Int, inside: Bool) {
        let slices = min(slices, Self.cacheSize - 1)
        guard slices >= 2, loops >= 1, inner >= 0, outer > 0, inner <= outer else { return }
        let deltaRadius = Float(outer - inner)
        var sinCache = [Float](repeating: 0, count: slices + 1), cosCache = sinCache
        for i in 0...slices {
            let angle = Float(Double.pi * 360 / 180 * Double(i) / Double(slices))
            sinCache[i] = Float(sin(Double(angle)))
            cosCache[i] = Float(cos(Double(angle)))
        }
        sinCache[slices] = sinCache[0]
        cosCache[slices] = cosCache[0]
        normal(0, 0, inside ? -1 : 1)

        func ring(_ radius: Float, _ i: Int) -> Vec3 {
            Vec3(Double(radius * sinCache[i]), Double(radius * cosCache[i]), 0)
        }
        let finish: Int
        if inner == 0 {
            finish = loops - 1
            let radiusLow = Float(outer) - deltaRadius * (Float(loops - 1) / Float(loops))
            primitive(.triangleFan) { b in
                b.vertex(0, 0, 0)
                if inside {
                    for i in 0...slices { b.vertex(ring(radiusLow, i)) }
                } else {
                    for i in (0...slices).reversed() { b.vertex(ring(radiusLow, i)) }
                }
            }
        } else {
            finish = loops
        }
        for j in 0..<finish {
            let radiusLow = Float(outer) - deltaRadius * (Float(j) / Float(loops))
            let radiusHigh = Float(outer) - deltaRadius * (Float(j + 1) / Float(loops))
            primitive(.quadStrip) { b in
                for i in 0...slices {
                    if inside {
                        b.vertex(ring(radiusHigh, i))
                        b.vertex(ring(radiusLow, i))
                    } else {
                        b.vertex(ring(radiusLow, i))
                        b.vertex(ring(radiusHigh, i))
                    }
                }
            }
        }
    }
}

extension MeshBuilder {
    /// SGI GLU's `gluSphere` with GLU_FILL and GLU_SMOOTH and no texture coordinates: a fan at
    /// each pole (+Z first) and quad strips between them.
    mutating func tessellateSphere(radius: Double, slices: Int, stacks: Int, inside: Bool) {
        let slices = min(slices, Self.cacheSize - 1), stacks = min(stacks, Self.cacheSize - 1)
        guard slices >= 2, stacks >= 2, radius >= 0 else { return }
        var sinCacheA = [Float](repeating: 0, count: slices + 1), cosCacheA = sinCacheA
        var sinCacheB = [Float](repeating: 0, count: stacks + 1), cosCacheB = sinCacheB
        var sinNormalB = sinCacheB, cosNormalB = sinCacheB
        for i in 0..<slices {
            let angle = Float(2 * Double.pi * Double(i) / Double(slices))
            sinCacheA[i] = Float(sin(Double(angle)))
            cosCacheA[i] = Float(cos(Double(angle)))
        }
        let sign: Float = inside ? -1 : 1
        for j in 0...stacks {
            let angle = Float(Double.pi * Double(j) / Double(stacks))
            sinNormalB[j] = sign * Float(sin(Double(angle)))
            cosNormalB[j] = sign * Float(cos(Double(angle)))
            sinCacheB[j] = Float(radius * sin(Double(angle)))
            cosCacheB[j] = Float(radius * cos(Double(angle)))
        }
        // Make sure it comes to a point.
        sinCacheB[0] = 0
        sinCacheB[stacks] = 0
        sinCacheA[slices] = sinCacheA[0]
        cosCacheA[slices] = cosCacheA[0]

        func ringNormal(_ b: inout MeshBuilder, _ i: Int, _ sinB: Float, _ cosB: Float) {
            b.normal(Double(sinCacheA[i] * sinB), Double(cosCacheA[i] * sinB), Double(cosB))
        }
        func ringVertex(_ b: inout MeshBuilder, _ i: Int, _ ringRadius: Float, _ z: Float) {
            b.vertex(Double(ringRadius * sinCacheA[i]), Double(ringRadius * cosCacheA[i]), Double(z))
        }
        func pole(_ j: Int, apex: Double, ring: Int, outsideOrder: [Int]) {
            ringNormal(&self, min(j, slices), sinNormalB[j], cosNormalB[j])
            primitive(.triangleFan) { b in
                b.vertex(0, 0, apex)
                for i in inside ? outsideOrder.reversed() : outsideOrder {
                    ringNormal(&b, i, sinNormalB[ring], cosNormalB[ring])
                    ringVertex(&b, i, sinCacheB[ring], cosCacheB[ring])
                }
            }
        }
        pole(0, apex: radius, ring: 1, outsideOrder: Array((0...slices).reversed()))
        pole(stacks, apex: -radius, ring: stacks - 1, outsideOrder: Array(0...slices))

        for j in 1..<(stacks - 1) {
            let (high, low) = inside ? (j, j + 1) : (j + 1, j)
            primitive(.quadStrip) { b in
                for i in 0...slices {
                    ringNormal(&b, i, sinNormalB[high], cosNormalB[high])
                    ringVertex(&b, i, sinCacheB[high], cosCacheB[high])
                    ringNormal(&b, i, sinNormalB[low], cosNormalB[low])
                    ringVertex(&b, i, sinCacheB[low], cosCacheB[low])
                }
            }
        }
    }
}
