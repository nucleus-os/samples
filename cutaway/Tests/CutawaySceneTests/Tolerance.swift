/// Whether every component is within `tolerance` (NaN never is).
func within<V: SIMD>(_ a: V, _ b: V, _ tolerance: Double) -> Bool where V.Scalar: BinaryFloatingPoint {
    a.indices.allSatisfy { abs(Double(a[$0]) - Double(b[$0])) <= tolerance }
}
