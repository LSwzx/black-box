public struct TrainingConfig: Codable, Sendable, Equatable {
    public let network: NetworkConfig
    public let optimizer: OptimizerConfig
    public let batchSize: Int
    public let epochs: Int
    public let l2: Float
    public let seed: UInt64
    public let split: SplitPolicy

    public init(network: NetworkConfig, optimizer: OptimizerConfig, batchSize: Int,
                epochs: Int, l2: Float = 0, seed: UInt64, split: SplitPolicy = SplitPolicy()) throws {
        self.network = network
        self.optimizer = optimizer
        self.batchSize = batchSize
        self.epochs = epochs
        self.l2 = l2
        self.seed = seed
        self.split = network.task == .mnist ? split :
            SplitPolicy(validation: split.validation, test: split.test ?? 0.15)
        try validate()
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let network = try c.decode(NetworkConfig.self, forKey: .network)
        var split = try c.decode(SplitPolicy.self, forKey: .split)
        // 旧版本默认写入 0.15，实际始终使用独立保留集。只迁移这个旧默认值。
        if network.task == .mnist, split.test == 0.15 {
            split = SplitPolicy(validation: split.validation)
        }
        try self.init(network: network, optimizer: c.decode(OptimizerConfig.self, forKey: .optimizer),
                      batchSize: c.decode(Int.self, forKey: .batchSize), epochs: c.decode(Int.self, forKey: .epochs),
                      l2: c.decode(Float.self, forKey: .l2), seed: c.decode(UInt64.self, forKey: .seed), split: split)
    }

    func validate() throws {
        try network.validate()
        guard network.task != .mnist || split.test == nil else { throw EngineError.invalid("fixedTestSet") }
        try optimizer.validate()
        guard l2.isFinite, l2 >= 0, batchSize > 0, epochs > 0 else { throw EngineError.invalid("training") }
    }
}

public enum TrainingPhase: String, Sendable, Codable {
    case training, evaluating, completed
}
public struct TrainingCursor: Sendable, Codable, Equatable {
    public let phase: TrainingPhase
    public let epoch: Int
    public let nextOffset: Int
    public let step: UInt64
}
public enum TrainingEvent: Sendable {
    case batchCommitted(TrainingCursor)
    case evaluationProgress(processed: Int, total: Int)
    case epochCompleted(TrainingMetrics)
}
public enum TrainingControl: Sendable { case active, paused, cancelled }

public struct RandomState: Sendable, Codable, Equatable {
    let version: Int
    let generation: RandomStream
    var split: RandomStream
    var initialization: RandomStream
    var shuffle: RandomStream

    init(seed: UInt64, generated: UInt64?) {
        version = 1
        var master = RandomStream(seed)
        let initial = master.next()
        generation = RandomStream(generated ?? initial)
        split = RandomStream(master.next())
        initialization = RandomStream(master.next())
        shuffle = RandomStream(master.next())
    }
}

public struct Trainer {
    public let config: TrainingConfig
    public let partitions: Partitions
    public internal(set) var cursor: TrainingCursor
    public internal(set) var history: [TrainingMetrics] = []
    public private(set) var control: TrainingControl = .active
    let dataset: Dataset
    let preprocessing: Preprocessing
    let normalized: Tensor
    var network: NeuralNetwork
    var optimizer: Optimizer
    var random: RandomState
    var permutation: [Int]
    private var trainingMetrics: Metrics
    private var validationMetrics: Metrics

    public init(config: TrainingConfig, dataset: Dataset) throws {
        try config.validate()
        let task = config.network.task
        self.config = config
        self.dataset = dataset
        var streams = RandomState(seed: config.seed, generated: dataset.generationState)
        network = try NeuralNetwork(config: config.network, random: &streams.initialization)
        optimizer = try Optimizer(config: config.optimizer, parameters: network.parameters)
        partitions = try Partitions(dataset, task: task, policy: config.split, random: &streams.split)
        let steps = 1 + (partitions.training.count - 1) / config.batchSize
        guard steps <= Int.max / config.epochs else { throw EngineError.invalid("stepCount") }
        preprocessing = try Preprocessing(dataset, training: partitions.training, task: task)
        normalized = try preprocessing.apply(dataset.features)
        permutation = partitions.training
        streams.shuffle.shuffle(&permutation)
        random = streams
        cursor = TrainingCursor(phase: .training, epoch: 1, nextOffset: 0, step: 0)
        trainingMetrics = Metrics(task)
        validationMetrics = Metrics(task)
    }

    public mutating func pause() throws {
        guard control != .cancelled, cursor.phase != .completed else { throw EngineError.invalidPhase }
        control = .paused
    }
    public mutating func resume() throws {
        guard control == .paused else { throw EngineError.invalidPhase }
        control = .active
    }
    public mutating func cancel() throws {
        guard cursor.phase != .completed else { throw EngineError.invalidPhase }
        control = .cancelled
    }

    private func batch(_ ids: [Int], offset: Int) throws -> Batch {
        let end = offset + min(config.batchSize, ids.count - offset)
        return try dataset.batch(ids[offset..<end], normalized: normalized)
    }

    public mutating func advance() throws -> TrainingEvent {
        guard control == .active else { throw EngineError.invalidPhase }
        do { return try advanceOneChunk() }
        catch EngineError.layerFailure(let index, let operation) {
            throw EngineError.numericalFailure(epoch: cursor.epoch, offset: cursor.nextOffset,
                                               layer: index, operation: operation)
        } catch EngineError.nonFinite(let operation) {
            throw EngineError.numericalFailure(epoch: cursor.epoch, offset: cursor.nextOffset,
                                               layer: nil, operation: operation)
        }
    }

    private mutating func advanceOneChunk() throws -> TrainingEvent {
        switch cursor.phase {
        case .completed: throw EngineError.invalidPhase
        case .evaluating: return try evaluateChunk()
        case .training:
            let batch = try batch(permutation, offset: cursor.nextOffset)
            let result = try network.lossAndGradients(batch, l2: config.l2)
            let update = try optimizer.proposedUpdate(parameters: network.parameters, gradients: result.gradients)
            let step = cursor.step + 1
            let candidate = try NeuralNetwork(config: config.network, parameters: update.parameters)
            let state = try Optimizer(config: config.optimizer, parameters: update.parameters,
                                      restoring: update.state, step: step)
            let offset = try cursor.nextOffset + batch.features.dimensions().0
            // 所有可能抛错的计算必须在提交点之前完成。
            network = candidate
            optimizer = state
            cursor = TrainingCursor(phase: offset == permutation.count ? .evaluating : .training,
                                    epoch: cursor.epoch, nextOffset: offset, step: step)
            return .batchCommitted(cursor)
        }
    }

    private func accumulate(_ ids: [Int], into metrics: inout Metrics) throws {
        let b = try batch(ids, offset: metrics.count)
        try metrics.accumulate(output: network.predict(b.features), targets: b.targets)
    }

    private mutating func evaluateChunk() throws -> TrainingEvent {
        var train = trainingMetrics
        var valid = validationMetrics
        if train.count < partitions.training.count {
            try accumulate(partitions.training, into: &train)
        } else {
            try accumulate(partitions.validation, into: &valid)
        }
        let total = partitions.training.count + partitions.validation.count
        if train.count + valid.count < total {
            trainingMetrics = train
            validationMetrics = valid
            return .evaluationProgress(processed: train.count + valid.count, total: total)
        }
        let record = try TrainingMetrics(epoch: cursor.epoch, step: cursor.step, training: train.finish(),
                                         validation: valid.finish(), regularizationLoss: network.regularizationLoss(config.l2))
        history.append(record)
        trainingMetrics = Metrics(config.network.task)
        validationMetrics = Metrics(config.network.task)
        if cursor.epoch == config.epochs {
            cursor = TrainingCursor(phase: .completed, epoch: cursor.epoch, nextOffset: permutation.count, step: cursor.step)
        } else {
            permutation = partitions.training
            random.shuffle.shuffle(&permutation)
            cursor = TrainingCursor(phase: .training, epoch: cursor.epoch+1, nextOffset: 0, step: cursor.step)
        }
        return .epochCompleted(record)
    }

    func evaluate(_ ids: [Int]) throws -> SplitMetrics {
        var m = Metrics(config.network.task)
        while m.count < ids.count { try accumulate(ids, into: &m) }
        return try m.finish()
    }
    public func evaluateTest() throws -> SplitMetrics {
        guard cursor.phase == .completed else { throw EngineError.invalidPhase }
        return try evaluate(partitions.test)
    }
}
