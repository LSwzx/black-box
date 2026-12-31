public struct HiddenLayerConfig: Codable, Sendable, Equatable {
    public let width: Int
    public let activation: Activation
    public init(width: Int, activation: Activation) throws {
        guard (4...64).contains(width), activation != .linear else { throw EngineError.invalid("hidden") }
        self.width = width
        self.activation = activation
    }
}

public struct NetworkConfig: Codable, Sendable, Equatable {
    public let task: LearningTask
    public let hidden: [HiddenLayerConfig]
    public init(task: LearningTask, hidden: [HiddenLayerConfig]) throws {
        self.task = task
        self.hidden = hidden
        try validate()
    }
    func validate() throws {
        guard (1...3).contains(hidden.count),
              hidden.allSatisfy({ (4...64).contains($0.width) && $0.activation != .linear })
        else { throw EngineError.invalid("network") }
    }
    var sizes: [Int] { [task.inputs] + hidden.map(\.width) + [task.outputs] }
}

public struct LayerParameters: Sendable, Codable, Equatable {
    public let weight: Tensor
    public let bias: Tensor
}

struct Layer {
    var parameters: LayerParameters
    let activation: Activation

    func forward(_ input: Tensor) throws -> (z: Tensor, output: Tensor) {
        let z = try input.matmul(parameters.weight).addingBias(parameters.bias)
        return (z, try activation.apply(z))
    }
}

struct NeuralNetwork {
    private(set) var layers: [Layer]
    let config: NetworkConfig
    var parameters: [LayerParameters] { layers.map(\.parameters) }

    init(config: NetworkConfig, random: inout RandomStream) throws {
        try config.validate()
        let sizes = config.sizes
        let activations = config.hidden.map(\.activation) + [.linear]
        var initial: [LayerParameters] = []
        for (i, f) in activations.enumerated() {
            let (m, n) = (sizes[i], sizes[i+1])
            let radius = (6 / Float(f == .relu ? m : m+n)).squareRoot()
            let values = (0..<(m*n)).map { _ in (2 * random.unit() - 1) * radius }
            initial.append(LayerParameters(
                weight: try Tensor(shape: .matrix(rows: m, columns: n), values: values),
                bias: try Tensor(shape: .vector(n), values: Array(repeating: 0, count: n))))
        }
        try self.init(config: config, parameters: initial)
    }

    init(config: NetworkConfig, parameters: [LayerParameters]) throws {
        try config.validate()
        let sizes = config.sizes
        let activations = config.hidden.map(\.activation) + [.linear]
        guard parameters.count == activations.count else { throw EngineError.invalid("layerCount") }
        self.config = config
        self.layers = try parameters.enumerated().map { i, p in
            guard p.weight.shape == .matrix(rows: sizes[i], columns: sizes[i+1]),
                  p.bias.shape == .vector(sizes[i+1]) else { throw EngineError.invalid("parameters") }
            return Layer(parameters: p, activation: activations[i])
        }
    }

    func predict(_ features: Tensor) throws -> Tensor {
        var a = features
        for (i, layer) in layers.enumerated() {
            a = try atLayer(i, "predict") { try layer.forward(a).output }
        }
        return a
    }

    func forwardForTraining(_ input: Tensor) throws -> (activations: [Tensor], preactivations: [Tensor]) {
        var activations = [input]
        var preactivations: [Tensor] = []
        for (i, layer) in layers.enumerated() {
            let result = try atLayer(i, "forward") { try layer.forward(activations[i]) }
            preactivations.append(result.z)
            activations.append(result.output)
        }
        return (activations, preactivations)
    }
}
