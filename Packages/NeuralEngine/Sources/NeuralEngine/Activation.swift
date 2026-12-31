import Foundation

func sigmoid(_ z: Float) -> Float {
    let e = exp(-abs(z))
    return z >= 0 ? 1 / (1 + e) : e / (1 + e)
}

public enum Activation: String, Codable, Sendable {
    case relu, sigmoid, tanh, linear

    func apply(_ z: Tensor) throws -> Tensor {
        switch self {
        case .relu: return try z.map { max(0, $0) }
        case .sigmoid: return try z.map(NeuralEngine.sigmoid)
        case .tanh: return try z.map(Foundation.tanh)
        case .linear: return z
        }
    }

    func backward(upstream: Tensor, z: Tensor, output: Tensor) throws -> Tensor {
        guard z.shape == output.shape else { throw EngineError.mismatch(z.shape, output.shape) }
        guard upstream.shape == z.shape else { throw EngineError.mismatch(upstream.shape, z.shape) }
        switch self {
        case .relu: return try upstream.combine(z) { $1 > 0 ? $0 : 0 }
        case .sigmoid: return try upstream.combine(output) { $0 * $1 * (1 - $1) }
        case .tanh: return try upstream.combine(output) { $0 * (1 - $1 * $1) }
        case .linear: return upstream
        }
    }
}
