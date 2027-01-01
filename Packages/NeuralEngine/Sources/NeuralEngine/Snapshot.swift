public struct ModelSnapshot: Sendable, Codable, Equatable {
    public let version: Int
    public let network: NetworkConfig
    public let parameters: [LayerParameters]
    public let preprocessing: Preprocessing

    func restoredNetwork() throws -> NeuralNetwork {
        guard version == 1 else { throw EngineError.invalidSnapshot("modelVersion") }
        return try NeuralNetwork(config: network, parameters: parameters)
    }

    public func predict(_ rawFeatures: Tensor) throws -> Tensor {
        try restoredNetwork().predict(preprocessing.apply(rawFeatures))
    }
}

public struct TrainingSnapshot: Sendable, Codable, Equatable {
    public let version: Int
    public let config: TrainingConfig
    public let model: ModelSnapshot
    public let optimizer: OptimizerState
    public let cursor: TrainingCursor
    public let dataset: DatasetIdentity
    public let partitions: Partitions
    public let permutation: [Int]
    public let random: RandomState
    public let history: [TrainingMetrics]
}

extension TrainingSnapshot {
    /// 不依赖运行环境，不要求重算的浮点初始化和标准化结果逐位相同。
    @discardableResult
    public func validateStructure(dataset data: Dataset) throws -> [Int] {
        try config.validate()
        guard version == 1, random.version == 1, dataset == data.identity,
              model.network == config.network else { throw EngineError.invalidSnapshot("identity") }
        let d = config.network.task.inputs
        guard model.preprocessing.mean.shape == .vector(d), model.preprocessing.scale.shape == .vector(d),
              model.preprocessing.scale.values.allSatisfy({ $0 > 0 }) else {
            throw EngineError.invalidSnapshot("preprocessing")
        }
        let network = try model.restoredNetwork()
        _ = try Optimizer(config: config.optimizer, parameters: network.parameters,
                          restoring: optimizer, step: cursor.step)
        var streams = RandomState(seed: config.seed, generated: data.generationState)
        let expected = try Partitions(data, task: config.network.task, policy: config.split,
                                      random: &streams.split)
        guard partitions == expected, permutation.count == expected.training.count,
              random.split == streams.split, random.generation == streams.generation else {
            throw EngineError.invalidSnapshot("partitions")
        }
        let n = partitions.training.count
        let k = config.batchSize
        let steps = 1 + (n-1)/k
        guard steps <= Int.max / config.epochs else { throw EngineError.invalid("stepCount") }
        let c = cursor
        guard (1...config.epochs).contains(c.epoch),
              history.count == (c.phase == .completed ? c.epoch : c.epoch-1),
              c.phase != .completed || c.epoch == config.epochs,
              (0...n).contains(c.nextOffset),
              c.phase == .training ? (c.nextOffset < n && c.nextOffset % k == 0) : c.nextOffset == n
        else { throw EngineError.invalidSnapshot("cursor") }
        let completedSteps = c.nextOffset == n ? steps : c.nextOffset / k
        guard c.step == UInt64((c.epoch-1)*steps + completedSteps)
        else { throw EngineError.invalidSnapshot("step") }

        // v1 初始化每个权重消耗一个随机数，偏置不消耗。只重放整数流，
        // 避免跨系统比较浮点参数。先验证轮次与历史长度，避免按非法游标循环。
        for layer in model.parameters {
            for _ in layer.weight.values.indices { _ = streams.initialization.next() }
        }
        var order = expected.training
        for epoch in 1...c.epoch {
            if epoch > 1 { order = expected.training }
            streams.shuffle.shuffle(&order)
        }
        guard random == streams, permutation == order else {
            throw EngineError.invalidSnapshot("shuffle")
        }

        func counts(_ ids: [Int]) -> [Int] {
            guard case .classes(let labels) = data.targets else { return [] }
            var frequencies = [Int](repeating: 0, count: config.network.task == .mnist ? 10 : 2)
            for id in ids {
                if let index = data.indices[id] { frequencies[labels[index]] += 1 }
            }
            return frequencies
        }
        let trainCounts = counts(partitions.training)
        let validationCounts = counts(partitions.validation)
        for (i, record) in history.enumerated() {
            guard record.epoch == i+1, record.step == UInt64((i+1)*steps),
                  record.regularizationLoss.isFinite, record.regularizationLoss >= 0
            else { throw EngineError.invalidSnapshot("history") }
            try record.training.validate(config.network.task, expected: n, frequencies: trainCounts)
            try record.validation.validate(config.network.task, expected: partitions.validation.count,
                                           frequencies: validationCounts)
        }
        return trainCounts
    }
}

extension RandomStream {
    public init(from decoder: Decoder) throws {
        let hex = try decoder.singleValueContainer().decode(String.self)
        guard let value = UInt64(hex, radix: 16) else { throw EngineError.invalidSnapshot("random") }
        self.init(value)
    }
    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(String(state, radix: 16))
    }
}

extension SplitMetrics {
    fileprivate func validate(_ task: LearningTask, expected: Int, frequencies: [Int]) throws {
        guard count == expected, dataLoss.isFinite, dataLoss >= 0 else {
            throw EngineError.invalidSnapshot("metrics")
        }
        switch taskMetrics {
        case .regression(let mae):
            guard task == .sine, mae.isFinite, mae >= 0 else { throw EngineError.invalidSnapshot("mae") }
        case .classification(let accuracy, let matrix):
            let size = task == .mnist ? 10 : 2
            guard task != .sine, matrix.count == size, matrix.allSatisfy({ $0.count == size })
            else { throw EngineError.invalidSnapshot("confusion") }
            var remaining = count
            var correct = 0
            for i in 0..<size {
                var rowCount = 0
                for j in 0..<size {
                    let n = matrix[i][j]
                    guard n >= 0 && n <= remaining else { throw EngineError.invalidSnapshot("classCount") }
                    remaining -= n
                    rowCount += n
                    if i == j { correct += n }
                }
                guard rowCount == frequencies[i] else { throw EngineError.invalidSnapshot("classFrequency") }
            }
            guard remaining == 0, accuracy == Float(correct)/Float(count)
            else { throw EngineError.invalidSnapshot("accuracy") }
        }
    }
}

extension Trainer {
    public func modelSnapshot() -> ModelSnapshot {
        ModelSnapshot(version: 1, network: config.network, parameters: network.parameters,
                      preprocessing: preprocessing)
    }

    public func trainingSnapshot() -> TrainingSnapshot {
        TrainingSnapshot(version: 1, config: config, model: modelSnapshot(), optimizer: optimizer.state,
                         cursor: cursor, dataset: dataset.identity, partitions: partitions,
                         permutation: permutation, random: random, history: history)
    }

    public init(restoring saved: TrainingSnapshot, dataset: Dataset) throws {
        guard saved.version == 1, saved.dataset == dataset.identity,
              saved.model.network == saved.config.network, saved.random.version == 1
        else { throw EngineError.invalidSnapshot("identity") }

        // 从原始数据重建只读派生量，验证数据划分和预处理。不会执行训练更新。
        try self.init(config: saved.config, dataset: dataset)
        guard saved.partitions == partitions, saved.model.preprocessing == preprocessing
        else { throw EngineError.invalidSnapshot("partitions") }
        try saved.validateStructure(dataset: dataset)
        let c = saved.cursor
        if c.step == 0 {
            guard saved.model.parameters == network.parameters, saved.optimizer == optimizer.state
            else { throw EngineError.invalidSnapshot("initialState") }
        }

        network = try saved.model.restoredNetwork()
        optimizer = try Optimizer(config: config.optimizer, parameters: network.parameters,
                                  restoring: saved.optimizer, step: c.step)
        cursor = c
        history = saved.history
        permutation = saved.permutation
        random = saved.random
        // evaluating 时只清空评估累加器，末批已经提交，不重复更新。
    }
}
