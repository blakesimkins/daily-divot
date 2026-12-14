// Deterministic hashing and random numbers.
// These must match the web game bit for bit, so every player gets the same course.

/// 32-bit string hash used to turn a date into a course seed.
public func divotHash(_ s: String) -> UInt32 {
    var h: UInt32 = 1_779_033_703
    for scalar in s.unicodeScalars {
        // JS uses charCodeAt(0) of each code point; for BMP characters this is the scalar value.
        let c = UInt32(truncatingIfNeeded: scalar.value & 0xFFFF)
        h = (h ^ c) &* 3_432_918_353
        h = (h << 13) | (h >> 19)
    }
    return h
}

/// Mulberry32 generator. Returns doubles in [0, 1).
public struct SeededRandom {
    private var state: UInt32

    public init(seed: Int32) { state = UInt32(bitPattern: seed) }
    public init(seed: UInt32) { state = seed }

    public mutating func next() -> Double {
        state = state &+ 0x6D2B_79F5
        let a = state
        var t = (a ^ (a >> 15)) &* (1 | a)
        t = (t &+ ((t ^ (t >> 7)) &* (61 | t))) ^ t
        return Double(t ^ (t >> 14)) / 4_294_967_296.0
    }

    /// JS `(r() * n) | 0` for positive n.
    public mutating func int(_ n: Int) -> Int { Int(next() * Double(n)) }
}

/// JS `x | 0` (ToInt32) for finite values.
@inline(__always) func toInt32(_ x: Double) -> Int32 {
    Int32(truncatingIfNeeded: Int64(x.rounded(.towardZero)))
}
