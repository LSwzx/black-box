public struct DatasetIdentity: Sendable, Codable, Equatable {
    public let name: String
    public let version: Int
    public let checksum: String
}

public struct Dataset: Sendable {
    public let identity: DatasetIdentity
    public let ids: [Int]
    public let features: Tensor
    public let targets: Targets
    public let reservedTestIDs: [Int]
    public let generationState: UInt64?
    let indices: [Int: Int]

    public init(name: String, version: Int, ids: [Int], features: Tensor, targets: Targets,
                reservedTestIDs: [Int] = [], generationState: UInt64? = nil) throws {
        let (rows, cols) = try features.dimensions()
        guard !name.isEmpty, version > 0, ids.count == rows, Set(ids).count == rows,
              Set(reservedTestIDs).count == reservedTestIDs.count,
              Set(reservedTestIDs).isSubset(of: Set(ids)) else { throw EngineError.invalid("dataset") }
        self.ids = ids
        self.features = features
        self.targets = targets
        self.reservedTestIDs = reservedTestIDs.sorted()
        self.generationState = generationState
        indices = Dictionary(uniqueKeysWithValues: zip(ids, ids.indices))
        // 用稳定的内容校验值检测数据变化，不依赖随机化的 hashValue。
        var hash: UInt64 = 14695981039346656037
        func mix(_ word: UInt64) { hash = (hash ^ word) &* 1099511628211 }
        mix(UInt64(rows))
        mix(UInt64(cols))
        for id in ids { mix(UInt64(bitPattern: Int64(id))) }
        for x in features.values { mix(UInt64(x.bitPattern)) }
        switch targets {
        case .classes(let labels):
            guard labels.count == rows else { throw EngineError.invalid("labels") }
            mix(1)
            for label in labels { mix(UInt64(bitPattern: Int64(label))) }
        case .regression(let y):
            guard y.shape == .matrix(rows: rows, columns: 1) else { throw EngineError.invalid("targets") }
            mix(2)
            for x in y.values { mix(UInt64(x.bitPattern)) }
        }
        for id in self.reservedTestIDs { mix(UInt64(bitPattern: Int64(id))) }
        identity = DatasetIdentity(name: name, version: version, checksum: String(hash, radix: 16))
    }

    func batch(_ selection: ArraySlice<Int>, normalized: Tensor) throws -> Batch {
        let (_, d) = try normalized.dimensions()
        let rows = try selection.map { id in
            guard let index = indices[id] else { throw EngineError.invalid("sampleID") }
            return index
        }
        let shape = Shape.matrix(rows: rows.count, columns: d)
        let input = try Tensor(shape: shape, values: rows.flatMap { normalized.values[($0*d)..<($0*d+d)] })
        switch targets {
        case .classes(let y): return Batch(features: input, targets: .classes(rows.map { y[$0] }))
        case .regression(let y):
            let labels = try Tensor(shape: .matrix(rows: rows.count, columns: 1), values: rows.map { y.values[$0] })
            return Batch(features: input, targets: .regression(labels))
        }
    }
}

extension RandomStream {
    mutating func shuffle(_ ids: inout [Int]) {
        for i in ids.indices.reversed() where i > 0 {
            let n = UInt64(i+1)
            let threshold = (0 &- n) % n
            var x = next()
            while x < threshold { x = next() }
            ids.swapAt(i, Int(x % n))
        }
    }
}

public struct SplitPolicy: Sendable, Codable, Equatable {
    public let validation: Float
    /// nil 表示使用数据集保留集，或由 TrainingConfig 选择非保留集的默认比例。
    public let test: Float?
    public init(validation: Float = 0.15, test: Float? = nil) {
        self.validation = validation
        self.test = test
    }
}

public struct Partitions: Sendable, Codable, Equatable {
    public let training: [Int]
    public let validation: [Int]
    public let test: [Int]

    init(_ data: Dataset, task: LearningTask, policy: SplitPolicy, random: inout RandomStream) throws {
        let (_, cols) = try data.features.dimensions()
        let fixed = !data.reservedTestIDs.isEmpty
        let test = policy.test ?? (fixed ? 0 : 0.15)
        guard cols == task.inputs, policy.validation > 0, test >= 0,
              policy.validation + test < 1, (task == .mnist) == fixed,
              !fixed || policy.test == nil
        else { throw EngineError.invalid("split") }
        try data.targets.validate(task: task, count: data.ids.count)
        let reserved = Set(data.reservedTestIDs)
        var groups = [[Int]](repeating: [], count: task == .binaryPoints ? 2 : task.outputs)
        for (i,id) in data.ids.enumerated() where !reserved.contains(id) {
            if case .classes(let labels) = data.targets { groups[labels[i]].append(id) }
            else { groups[0].append(id) }
        }
        var train: [Int] = [], valid: [Int] = [], held = data.reservedTestIDs
        for var ids in groups {
            ids.sort()
            random.shuffle(&ids)
            let t = reserved.isEmpty ? Int(Float(ids.count) * test) : 0
            let v = Int(Float(ids.count) * policy.validation)
            guard t + v < ids.count else { throw EngineError.invalid("missingClass") }
            held += ids.prefix(t)
            valid += ids.dropFirst(t).prefix(v)
            train += ids.dropFirst(t+v)
        }
        guard !valid.isEmpty && !held.isEmpty else { throw EngineError.invalid("emptySplit") }
        training = train.sorted()
        validation = valid.sorted()
        self.test = held.sorted()
    }
}

public struct Preprocessing: Sendable, Codable, Equatable {
    public let mean: Tensor
    public let scale: Tensor

    init(_ data: Dataset, training: [Int], task: LearningTask) throws {
        let d = task.inputs
        var mu = [Float](repeating: 0, count: d)
        var variance = mu
        if task == .mnist {
            variance = Array(repeating: 255, count: d)
        } else {
            // 只用训练行，按稳定 ID 顺序在线计算总体方差。
            for (k,id) in training.enumerated() {
                guard let i = data.indices[id] else { throw EngineError.invalid("sampleID") }
                for j in 0..<d {
                    let x = data.features.values[i*d+j]
                    let diff = x - mu[j]
                    mu[j] += diff / Float(k+1)
                    variance[j] += diff * (x - mu[j])
                }
            }
            variance = variance.map { $0 == 0 ? 1 : ($0 / Float(training.count)).squareRoot() }
        }
        mean = try Tensor(shape: .vector(d), values: mu)
        scale = try Tensor(shape: .vector(d), values: variance)
    }

    func apply(_ input: Tensor) throws -> Tensor {
        let (_, d) = try input.dimensions()
        guard mean.shape == .vector(d), scale.shape == .vector(d), scale.values.allSatisfy({ $0 > 0 })
        else { throw EngineError.invalid("preprocessing") }
        return try Tensor(shape: input.shape, values: input.values.indices.map {
            (input.values[$0] - mean.values[$0 % d]) / scale.values[$0 % d]
        })
    }
}
