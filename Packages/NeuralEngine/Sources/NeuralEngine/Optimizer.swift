import Foundation

public enum OptimizerConfig: Codable, Sendable, Equatable {
    case sgd(learningRate: Float)
    case adam(learningRate: Float, beta1: Float = 0.9, beta2: Float = 0.999, epsilon: Float = 1e-8)

    func validate() throws {
        switch self {
        case .sgd(let rate):
            guard rate.isFinite && rate > 0 else { throw EngineError.invalid("learningRate") }
        case .adam(let rate, let b1, let b2, let epsilon):
            guard rate.isFinite && rate > 0, (0..<1).contains(b1), (0..<1).contains(b2),
                  epsilon.isFinite && epsilon > 0 else { throw EngineError.invalid("adam") }
        }
    }
}

public enum OptimizerState: Codable, Sendable, Equatable {
    case sgd
    case adam(step: UInt64, first: [LayerParameters], second: [LayerParameters])
}

struct Optimizer {
    let config: OptimizerConfig
    let state: OptimizerState

    init(config: OptimizerConfig, parameters: [LayerParameters], restoring: OptimizerState? = nil,
         step: UInt64 = 0) throws {
        try config.validate()
        self.config = config
        switch (config, restoring) {
        case (.sgd, nil), (.sgd, .sgd): state = .sgd
        case (.adam, nil):
            let zero = try parameters.map {
                try LayerParameters(weight: $0.weight.scaled(by: 0), bias: $0.bias.scaled(by: 0))
            }
            state = .adam(step: 0, first: zero, second: zero)
        case (.adam, .adam(let t, let first, let second)):
            guard t == step, first.count == parameters.count, second.count == parameters.count
            else { throw EngineError.invalidSnapshot("adamStep") }
            for i in parameters.indices {
                let p = parameters[i]
                for m in [first[i],second[i]] {
                    guard m.weight.shape == p.weight.shape, m.bias.shape == p.bias.shape
                    else { throw EngineError.invalidSnapshot("momentShape") }
                }
                guard second[i].weight.values.allSatisfy({ $0 >= 0 }),
                      second[i].bias.values.allSatisfy({ $0 >= 0 })
                else { throw EngineError.invalidSnapshot("variance") }
            }
            state = .adam(step: t, first: first, second: second)
        default: throw EngineError.invalidSnapshot("optimizer")
        }
    }

    // 候选值独立生成，全网共享一个步号。传入的梯度已经包含权重的 L2 项。
    func proposedUpdate(parameters: [LayerParameters], gradients: [LayerGradient]) throws
        -> (parameters: [LayerParameters], state: OptimizerState) {
        guard parameters.count == gradients.count else { throw EngineError.invalid("gradientCount") }
        switch (config, state) {
        case (.sgd(let rate), .sgd):
            let next = try parameters.indices.map { i in
                try atLayer(i, "sgd") {
                    let (p,g) = (parameters[i], gradients[i])
                    return try LayerParameters(weight: p.weight.subtracting(g.weight.scaled(by: rate)),
                                               bias: p.bias.subtracting(g.bias.scaled(by: rate)))
                }
            }
            return (next, .sgd)
        case let (.adam(rate,b1,b2,epsilon), .adam(t,first,second)):
            guard t < UInt64.max, first.count == parameters.count else { throw EngineError.invalid("step") }
            let correction1 = 1 - pow(b1, Float(t+1))
            let correction2 = 1 - pow(b2, Float(t+1))
            func update(_ p: Tensor, _ g: Tensor, _ m: Tensor, _ v: Tensor) throws -> (Tensor,Tensor,Tensor) {
                let a = try m.combine(g) { b1 * $0 + (1-b1) * $1 }
                let b = try v.combine(g) { b2 * $0 + (1-b2) * $1 * $1 }
                let corrected = try b.divided(by: correction2)
                let delta = try a.divided(by: correction1).combine(corrected) {
                    rate * $0 / ($1.squareRoot() + epsilon)
                }
                return (try p.subtracting(delta), a, b)
            }
            var next: [LayerParameters] = []
            var m: [LayerParameters] = []
            var v: [LayerParameters] = []
            for i in parameters.indices {
                let w = try atLayer(i, "adam.weight") {
                    try update(parameters[i].weight, gradients[i].weight, first[i].weight, second[i].weight)
                }
                let b = try atLayer(i, "adam.bias") {
                    try update(parameters[i].bias, gradients[i].bias, first[i].bias, second[i].bias)
                }
                next.append(LayerParameters(weight: w.0, bias: b.0))
                m.append(LayerParameters(weight: w.1, bias: b.1))
                v.append(LayerParameters(weight: w.2, bias: b.2))
            }
            return (next, .adam(step: t+1, first: m, second: v))
        default: throw EngineError.invalid("optimizer")
        }
    }
}
