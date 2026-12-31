extension Shape {
    func count() throws -> Int {
        switch self {
        case .vector(let n) where n > 0: return n
        case .matrix(let r, let c) where r > 0 && c > 0 && r <= Int.max / c: return r * c
        default: throw EngineError.invalid("shape")
        }
    }
}

public struct Tensor: Sendable, Codable, Equatable {
    public let shape: Shape
    private(set) var values: ContiguousArray<Float>

    public init(shape: Shape, values: [Float]) throws {
        guard try shape.count() == values.count else { throw EngineError.invalid("elementCount") }
        guard values.allSatisfy(\.isFinite) else { throw EngineError.nonFinite("tensor") }
        self.shape = shape
        self.values = ContiguousArray(values)
    }

    enum Key: CodingKey { case shape, bits }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Key.self)
        try self.init(shape: c.decode(Shape.self, forKey: .shape),
                      values: c.decode([UInt32].self, forKey: .bits).map(Float.init(bitPattern:)))
    }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Key.self)
        try c.encode(shape, forKey: .shape)
        try c.encode(values.map(\.bitPattern), forKey: .bits)
    }

    func dimensions() throws -> (Int, Int) {
        guard case let .matrix(r, c) = shape else { throw EngineError.invalid("matrix") }
        return (r, c)
    }

    private func checked(_ i: Int, _ limit: Int) throws -> Int {
        guard (0..<limit).contains(i) else { throw EngineError.index(i, limit: limit) }
        return i
    }
    private func offset(_ row: Int, _ column: Int) throws -> Int {
        let (r, c) = try dimensions()
        return try checked(row, r) * c + checked(column, c)
    }
    private func offset(_ index: Int) throws -> Int {
        guard case .vector(let n) = shape else { throw EngineError.invalid("vector") }
        return try checked(index, n)
    }
    public func value(at index: Int) throws -> Float { values[try offset(index)] }
    public func value(row: Int, column: Int) throws -> Float { values[try offset(row, column)] }
    public mutating func set(_ value: Float, at index: Int) throws {
        values[try offset(index)] = try finite(value, "set")
    }
    public mutating func set(_ value: Float, row: Int, column: Int) throws {
        values[try offset(row, column)] = try finite(value, "set")
    }

    func map(_ f: (Float) -> Float) throws -> Tensor {
        try Tensor(shape: shape, values: values.map(f))
    }
    func combine(_ other: Tensor, _ f: (Float, Float) -> Float) throws -> Tensor {
        guard shape == other.shape else { throw EngineError.mismatch(shape, other.shape) }
        return try Tensor(shape: shape, values: zip(values, other.values).map(f))
    }
    public func adding(_ rhs: Tensor) throws -> Tensor { try combine(rhs, +) }
    public func subtracting(_ rhs: Tensor) throws -> Tensor { try combine(rhs, -) }
    public func multiplyingElements(by rhs: Tensor) throws -> Tensor { try combine(rhs, *) }
    public func adding(_ x: Float) throws -> Tensor { try map { $0 + x } }
    public func subtracting(_ x: Float) throws -> Tensor { try map { $0 - x } }
    public func scaled(by x: Float) throws -> Tensor { try map { $0 * x } }
    public func divided(by x: Float) throws -> Tensor {
        guard x.isFinite && x != 0 else { throw EngineError.invalid("divisor") }
        return try map { $0 / x }
    }

    public func matmul(_ rhs: Tensor) throws -> Tensor {
        let (m, k) = try dimensions()
        let (p, n) = try rhs.dimensions()
        guard k == p else { throw EngineError.mismatch(shape, rhs.shape) }
        let out = Shape.matrix(rows: m, columns: n)
        var result = [Float](repeating: 0, count: try out.count())
        for i in 0..<m {
            for a in 0..<k {
                let x = values[i*k+a]
                for j in 0..<n { result[i*n+j] += x * rhs.values[a*n+j] }
            }
        }
        return try Tensor(shape: out, values: result)
    }
    public func transposed() throws -> Tensor {
        let (r, c) = try dimensions()
        var result = Array(values)
        for i in 0..<r {
            for j in 0..<c { result[j*r+i] = values[i*c+j] }
        }
        return try Tensor(shape: .matrix(rows: c, columns: r), values: result)
    }
    func addingBias(_ bias: Tensor) throws -> Tensor {
        let (_, c) = try dimensions()
        guard bias.shape == .vector(c) else { throw EngineError.mismatch(.vector(c), bias.shape) }
        return try Tensor(shape: shape, values: values.indices.map { values[$0] + bias.values[$0 % c] })
    }
    func sumRows() throws -> Tensor {
        let (_, c) = try dimensions()
        var result = [Float](repeating: 0, count: c)
        for i in values.indices { result[i % c] += values[i] }
        return try Tensor(shape: .vector(c), values: result)
    }
}
