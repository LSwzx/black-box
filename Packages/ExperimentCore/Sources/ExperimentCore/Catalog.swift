import Foundation
import NeuralEngine

public enum ExperimentError: Error, Equatable, Sendable {
    case missingEpoch, modelUnavailable
    case invalidName, wrongTask, missingResource, incompatibleData, incompatibleEnvironment
    case confirmationRequired, notDamaged, inconsistentRecord, invalidTransition, busy, incomplete, unsupportedVersion
}

public enum BuiltIn: String, Sendable, Codable, CaseIterable {
    case points, noisyPoints, sine, mnist

    public var task: LearningTask {
        switch self {
        case .points, .noisyPoints: .binaryPoints
        case .sine: .sine
        case .mnist: .mnist
        }
    }

    // 不通过应用的 Preset 别名公开整份特征和标签。绘图只走 ModelInspection。
    func load() throws -> Dataset {
        var x: [Float] = []
        var labels: [Int] = []
        var reserved: [Int] = []
        switch self {
        case .points:
            for i in 0..<80 {
                x += [i < 40 ? -1 : 1, Float(i % 40)/39]
                labels.append(i/40)
            }
        case .noisyPoints:
            // 固定噪声与训练随机流隔离，标签由坐标和噪声共同决定。
            var random = RandomStream.generation(seed: 913)
            for _ in 0..<100 {
                let a = Float(random.next() >> 40) / 8388608 - 1
                let b = Float(random.next() >> 40) / 8388608 - 1
                x += [a,b]
                let category = a*b > 0 ? 1 : 0
                labels.append(random.next() % 5 == 0 ? 1-category : category)
            }
        case .sine:
            x = (0..<129).map { (Float($0)/64 - 1) * Float.pi }
            let shape = Shape.matrix(rows: x.count, columns: 1)
            return try Dataset(name: rawValue, version: 1, ids: Array(x.indices),
                               features: Tensor(shape: shape, values: x),
                               targets: .regression(Tensor(shape: shape, values: x.map(Foundation.sin))))
        case .mnist:
            guard let url = Bundle.module.url(forResource: "mnist", withExtension: "bin", subdirectory: "Samples")
            else { throw ExperimentError.missingResource }
            let bytes = try Data(contentsOf: url)
            guard bytes.count == 785 * 500 else { throw ExperimentError.incompatibleData }
            for i in 0..<500 {
                let start = i*785
                labels.append(Int(bytes[start]))
                x += bytes[(start+1)..<(start+785)].map(Float.init)
            }
            reserved = Array(400..<500)
        }
        let shape = Shape.matrix(rows: labels.count, columns: self == .mnist ? 784 : 2)
        return try Dataset(name: rawValue, version: 1, ids: Array(labels.indices),
                           features: Tensor(shape: shape, values: x), targets: .classes(labels),
                           reservedTestIDs: reserved)
    }
}

public struct ExperimentConfig: Sendable, Codable, Equatable {
    public let dataset: BuiltIn
    public let training: TrainingConfig

    public init(dataset: BuiltIn, training: TrainingConfig) throws {
        guard dataset.task == training.network.task else { throw ExperimentError.wrongTask }
        self.dataset = dataset
        self.training = training
    }

    public static func demo(_ dataset: BuiltIn = .points) throws -> ExperimentConfig {
        let noisy = dataset == .noisyPoints
        let hidden = try HiddenLayerConfig(width: noisy ? 48 : 16, activation: noisy ? .relu : .tanh)
        let network = try NetworkConfig(task: dataset.task, hidden: noisy ? [hidden,hidden] : [hidden])
        let training = try TrainingConfig(network: network, optimizer: .adam(learningRate: 0.01),
                                          batchSize: dataset == .mnist ? 32 : 8,
                                          epochs: noisy ? 60 : 30, seed: 42)
        return try ExperimentConfig(dataset: dataset, training: training)
    }
}
