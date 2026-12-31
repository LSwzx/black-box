public struct RandomStream: Sendable, Equatable, Codable {
    public private(set) var state: UInt64
    init(_ seed: UInt64) { state = seed }

    public static func generation(seed: UInt64) -> RandomStream {
        var root = RandomStream(seed)
        return RandomStream(root.next())
    }

    // SplitMix64 v1，所有整数运算按 64 位回绕。
    public mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var x = state
        x = (x ^ (x >> 30)) &* 0xBF58476D1CE4E5B9
        x = (x ^ (x >> 27)) &* 0x94D049BB133111EB
        return x ^ (x >> 31)
    }

    mutating func unit() -> Float { Float(next() >> 40) / 16777216 }
}
