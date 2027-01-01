import NeuralEngine

/// 同一份只读模型和原始数据可供多个图表复用。
public struct ModelInspection: Sendable {
    let model: ModelSnapshot
    let data: Dataset
    public let cursor: TrainingCursor
    public var sampleIDs: [Int] { data.ids }

    public func activations(sampleIDs: [Int]) throws -> [ActivationSnapshot] {
        try model.activations(in: data, sampleIDs: sampleIDs)
    }

    public func activations(input: [Float]) throws -> ActivationSnapshot {
        try model.activations(input: input)
    }

    public func weights(layer: Int) throws -> WeightVisualizationData {
        try model.weights(layer: layer)
    }

    public func boundary(resolution: Int = 64) throws -> DecisionBoundary {
        try model.boundary(in: data, resolution: resolution)
    }
}
