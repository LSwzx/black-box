import NeuralEngine

/// 同一份只读模型和原始数据可供多个图表复用。
public struct ModelInspection: Sendable {
    let model: ModelSnapshot
    let data: Dataset
    public let cursor: TrainingCursor
    /// 只暴露该模型对应的训练分区。历史模型沿用各自快照中的分区。
    public let sampleIDs: [Int]

    public func activations(sampleIDs: [Int]) throws -> [ActivationSnapshot] {
        guard (1...32).contains(sampleIDs.count) else { throw EngineError.invalid("sampleCount") }
        guard sampleIDs.allSatisfy(self.sampleIDs.contains) else { throw EngineError.invalid("sampleID") }
        return try model.activations(in: data, sampleIDs: sampleIDs)
    }

    public func activations(input: [Float]) throws -> ActivationSnapshot {
        try model.activations(input: input)
    }

    public func weights(layer: Int) throws -> WeightVisualizationData {
        try model.weights(layer: layer)
    }

    public func boundary(resolution: Int = 64) throws -> DecisionBoundary {
        try model.boundary(in: data, sampleIDs: sampleIDs, resolution: resolution)
    }
}

extension ModelInspection {
    public func forwardTrace(sampleID: Int) throws -> ForwardPassTrace {
        guard sampleIDs.contains(sampleID) else { throw EngineError.invalid("sampleID") }
        return try model.forwardTrace(in: data, sampleID: sampleID)
    }
}
