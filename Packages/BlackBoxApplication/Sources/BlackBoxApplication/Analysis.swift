import Foundation
import ExperimentCore
import ResearchCore
import NeuralEngine

public enum AdviceError: Error, Equatable, Sendable {
    case unrelatedOrInsufficient, unchangedConfiguration
}

public struct Analysis: Sendable {
    let manager: ExperimentManager

    public func inspect(_ id: UUID, savedEpoch: Int? = nil) async throws -> Charts {
        if let savedEpoch {
            return try await Charts(view: manager.inspect(id, savedEpoch: savedEpoch))
        }
        return try await Charts(view: manager.inspect(id))
    }

    public func diagnose(_ id: UUID) async throws -> Report {
        let record = try await manager.detail(id)
        return Researcher.analyze(record.summary)
    }

    /// 必须由调用方提交用户选择的配置，建议本身没有修改或启动实验的权限。
    public func apply(_ finding: Suggestion, to id: UUID, confirmed: Bool,
                      name: String, config: Configuration) async throws -> UUID {
        guard confirmed else { throw ExperimentFailure.confirmationRequired }
        let source = try await manager.detail(id)
        guard source.status == .completed, finding.confidence != .insufficient,
              Researcher.analyze(source.summary).findings.contains(finding)
        else { throw AdviceError.unrelatedOrInsufficient }
        guard source.config != config else { throw AdviceError.unchangedConfiguration }
        return try await manager.createVariant(of: id, name: name, config: config)
    }
}

public struct Charts: Sendable {
    let view: ModelInspection
    public var cursor: TrainingCursor { view.cursor }
    public var sampleIDs: [Int] { view.sampleIDs }

    public func activations(sampleIDs: [Int]) async throws -> [Activations] {
        try view.activations(sampleIDs: sampleIDs)
    }

    public func activations(input: [Float]) async throws -> Activations {
        try view.activations(input: input)
    }

    public func weights(layer: Int) async throws -> LayerWeights {
        try view.weights(layer: layer)
    }

    public func boundary(resolution: Int = 64) async throws -> Boundary {
        try view.boundary(resolution: resolution)
    }
}

public typealias ForwardTrace = ForwardPassTrace

extension Charts {
    public func forwardTrace(sampleID: Int) async throws -> ForwardTrace {
        try view.forwardTrace(sampleID: sampleID)
    }
}
