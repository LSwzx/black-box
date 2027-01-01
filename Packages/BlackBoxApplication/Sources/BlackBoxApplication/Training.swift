import Foundation
import ExperimentCore
import NeuralEngine

public typealias EpochMetrics = TrainingMetrics

public struct Training: Sendable {
    let manager: ExperimentManager

    public func events(for id: UUID) async throws -> AsyncStream<ProgressEvent> {
        try await manager.events(for: id)
    }

    public func start(_ id: UUID) async throws { try await manager.start(id) }
    public func start(_ id: UUID, paced: Bool) async throws { try await manager.start(id, paced: paced) }
    public func resume(_ id: UUID, paced: Bool) async throws { try await manager.resume(id, paced: paced) }
    public func pause(_ id: UUID) async throws { try await manager.pause(id) }
    public func resume(_ id: UUID) async throws { try await manager.resume(id) }
    public func cancel(_ id: UUID) async throws { try await manager.cancel(id) }
    public func wait(_ id: UUID) async throws -> Experiment { try await manager.wait(id) }
    public func history(_ id: UUID) async throws -> History { try await manager.history(id) }
    public func availableModelEpochs(_ id: UUID) async throws -> [Int] {
        try await manager.availableModelEpochs(id)
    }
}
