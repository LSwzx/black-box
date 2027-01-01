/// 统计使用 Double 累加，避免大量有限 Float 相加时溢出。
public struct ValueStatistics: Sendable, Equatable {
    public let minimum: Float
    public let maximum: Float
    public let mean: Float

    init(_ values: [Float]) throws {
        guard let low = values.min(), let high = values.max(), values.allSatisfy(\.isFinite)
        else { throw EngineError.nonFinite("visualization") }
        minimum = low
        maximum = high
        mean = Float(values.reduce(0.0) { $0 + Double($1) } / Double(values.count))
    }
}

public struct LayerActivationSnapshot: Sendable, Equatable {
    public let layerIndex: Int
    public let neuronValues: [Float]
    public let statistics: ValueStatistics
}

public struct ActivationSnapshot: Sendable, Equatable {
    public let sampleID: Int?
    /// 包括末尾 Linear 层，输出保留原始 logits 或回归值。
    public let layers: [LayerActivationSnapshot]
    public var rawOutput: [Float] { layers.last?.neuronValues ?? [] }
}

public struct WeightVisualizationData: Sendable, Equatable {
    public let layerIndex: Int
    public let rows: Int
    public let columns: Int
    /// 输入单元为行，输出单元为列，按行存放。
    public let weights: [Float]
    public let biases: [Float]
    public let statistics: ValueStatistics
    public let absoluteStatistics: ValueStatistics
    public let absoluteBinEdges: [Float]
    /// 左闭右开，最后一桶无上界。
    public let absoluteCounts: [Int]
}

extension ModelSnapshot {
    public func weights(layer: Int) throws -> WeightVisualizationData {
        let checked = try restoredNetwork()
        guard checked.layers.indices.contains(layer) else { throw EngineError.invalid("layerIndex") }
        let p = checked.layers[layer].parameters
        let (rows, cols) = try p.weight.dimensions()
        let values = Array(p.weight.values)
        let magnitudes = values.map(abs)
        let edges: [Float] = [0, 0.01, 0.1, 0.5, 1]
        var counts = Array(repeating: 0, count: edges.count)
        for v in magnitudes { counts[edges.lastIndex { $0 <= v } ?? 0] += 1 }
        return try WeightVisualizationData(layerIndex: layer, rows: rows, columns: cols,
            weights: values, biases: Array(p.bias.values), statistics: ValueStatistics(values),
            absoluteStatistics: ValueStatistics(magnitudes), absoluteBinEdges: edges, absoluteCounts: counts)
    }

    public func activations(input: [Float]) throws -> ActivationSnapshot {
        guard input.count == network.task.inputs else { throw EngineError.invalid("inputWidth") }
        let raw = try Tensor(shape: .matrix(rows: 1, columns: input.count), values: input)
        return try inspect(raw, ids: [nil])[0]
    }

    public func activations(in dataset: Dataset, sampleIDs: [Int]) throws -> [ActivationSnapshot] {
        guard (1...32).contains(sampleIDs.count) else { throw EngineError.invalid("sampleCount") }
        let raw = try dataset.batch(sampleIDs[...], normalized: dataset.features).features
        return try inspect(raw, ids: sampleIDs)
    }

    private func inspect(_ raw: Tensor, ids: [Int?]) throws -> [ActivationSnapshot] {
        let model = try restoredNetwork()
        let trace = try model.forwardForTraining(preprocessing.apply(raw))
        return try ids.enumerated().map { row, id in
            let layers = try trace.activations.dropFirst().enumerated().map { index, output in
                let width = try output.dimensions().1
                let values = Array(output.values[(row * width)..<((row + 1) * width)])
                return try LayerActivationSnapshot(layerIndex: index, neuronValues: values,
                                                   statistics: ValueStatistics(values))
            }
            return ActivationSnapshot(sampleID: id, layers: layers)
        }
    }
}

public struct LabeledPoint: Sendable, Equatable {
    public let id: Int
    public let x: Float
    public let y: Float
    public let label: Int
}

public struct GridPrediction: Sendable, Equatable {
    public let x: Float
    public let y: Float
    public let probability: Float
    public let predictedClass: Int
}

public struct DecisionBoundary: Sendable, Equatable {
    public let samples: [LabeledPoint]
    public let xRange: ClosedRange<Float>
    public let yRange: ClosedRange<Float>
    public let resolution: Int
    /// y 由小到大，每行 x 由小到大。包含四条边。
    public let grid: [GridPrediction]
}

extension ModelSnapshot {
    /// 模型本身不保存数据分区，调用方必须显式选择样本。坐标范围也只来自所选行。
    public func boundary(in data: Dataset, sampleIDs: [Int], resolution: Int = 64) throws -> DecisionBoundary {
        guard (2...128).contains(resolution) else { throw EngineError.invalid("resolution") }
        guard network.task == .binaryPoints, case .classes(let labels) = data.targets,
              data.features.shape == .matrix(rows: data.ids.count, columns: 2)
        else { throw EngineError.invalid("boundaryTask") }
        guard !sampleIDs.isEmpty, sampleIDs.count <= data.ids.count, Set(sampleIDs).count == sampleIDs.count
        else { throw EngineError.invalid("sampleCount") }
        let model = try restoredNetwork()
        let points = try sampleIDs.map { id -> LabeledPoint in
            guard let i = data.indices[id] else { throw EngineError.invalid("sampleID") }
            guard labels[i] == 0 || labels[i] == 1 else { throw EngineError.invalid("labels") }
            return LabeledPoint(id: id, x: data.features.values[i*2], y: data.features.values[i*2+1], label: labels[i])
        }
        let xs = try ValueStatistics(points.map(\.x))
        let ys = try ValueStatistics(points.map(\.y))
        func coordinate(_ stats: ValueStatistics, _ i: Int) -> Float {
            if i == resolution - 1 { return stats.maximum }
            let fraction = Double(i) / Double(resolution - 1)
            return Float((1 - fraction) * Double(stats.minimum) + fraction * Double(stats.maximum))
        }

        var grid: [GridPrediction] = []
        let count = resolution * resolution
        grid.reserveCapacity(count)
        for start in stride(from: 0, to: count, by: 256) {
            try Task.checkCancellation()
            let size = min(256, count - start)
            var raw: [Float] = []
            raw.reserveCapacity(2 * size)
            for i in start..<(start + size) {
                raw.append(coordinate(xs, i % resolution))
                raw.append(coordinate(ys, i / resolution))
            }
            let input = try Tensor(shape: .matrix(rows: size, columns: 2), values: raw)
            let logits = try model.predict(preprocessing.apply(input))
            for (i, z) in logits.values.enumerated() {
                grid.append(GridPrediction(x: raw[i*2], y: raw[i*2+1],
                                           probability: sigmoid(z), predictedClass: z >= 0 ? 1 : 0))
            }
        }
        return DecisionBoundary(samples: points, xRange: xs.minimum...xs.maximum,
            yRange: ys.minimum...ys.maximum, resolution: resolution, grid: grid)
    }
}

/// 单次只读前向计算。第 0 层是预处理后的输入，其余层与参数矩阵一一对应。
public struct ForwardPassTrace: Sendable, Equatable {
    public enum Prediction: Sendable, Equatable {
        case category(Int)
        case value(Float)
    }
    public let sampleID: Int
    public let rawInput: [Float]
    public let layers: [LayerActivationSnapshot]
    public let preactivations: [[Float]]
    public let prediction: Prediction
}

extension ModelSnapshot {
    public func forwardTrace(in data: Dataset, sampleID: Int) throws -> ForwardPassTrace {
        let raw = try data.batch([sampleID][...], normalized: data.features).features
        let pass = try restoredNetwork().forwardForTraining(preprocessing.apply(raw))
        let layers = try pass.activations.enumerated().map { index, tensor in
            let values = Array(tensor.values)
            return LayerActivationSnapshot(layerIndex: index, neuronValues: values,
                                           statistics: try ValueStatistics(values))
        }
        guard let output = layers.last?.neuronValues, let first = output.first else {
            throw EngineError.invalid("output")
        }
        let prediction: ForwardPassTrace.Prediction
        switch network.task {
        case .binaryPoints: prediction = .category(first >= 0 ? 1 : 0)
        case .mnist:
            guard let best = output.indices.max(by: { output[$0] < output[$1] }) else {
                throw EngineError.invalid("output")
            }
            prediction = .category(best)
        case .sine: prediction = .value(first)
        }
        return ForwardPassTrace(sampleID: sampleID, rawInput: Array(raw.values), layers: layers,
                                preactivations: pass.preactivations.map { Array($0.values) },
                                prediction: prediction)
    }
}
