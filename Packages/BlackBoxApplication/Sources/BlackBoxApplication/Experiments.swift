import Foundation
import ExperimentCore

public struct Experiments: Sendable {
    let manager: ExperimentManager

    public func list() async throws -> [LibraryRow] { try await manager.list() }
    public func detail(_ id: UUID) async throws -> Experiment { try await manager.detail(id) }
    public func openDemo() async throws -> UUID { try await manager.importCompletedDemo() }

    public func create(name: String, config: Configuration) async throws -> UUID {
        try await manager.create(name: name, config: config)
    }

    public func update(_ id: UUID, config: Configuration) async throws {
        try await manager.update(id, config: config)
    }

    public func rename(_ id: UUID, to name: String) async throws {
        try await manager.rename(id, to: name)
    }

    public func delete(_ id: UUID) async throws { try await manager.delete(id) }

    public func quarantine(_ id: UUID, expectedRevision: Int, confirmed: Bool) async throws {
        try await manager.quarantineDamaged(id, expectedRevision: expectedRevision, confirmed: confirmed)
    }

    public func recoverPrevious(_ id: UUID, name: String) async throws -> UUID {
        try await manager.recoverPrevious(id, name: name)
    }

    public func restart(_ id: UUID, name: String) async throws -> UUID {
        try await manager.restartFromConfig(id, name: name)
    }

    public func reproduce(_ id: UUID, name: String) async throws -> UUID {
        try await manager.reproduce(id, name: name)
    }

    public func compare(_ first: UUID, _ second: UUID) async throws -> ExperimentComparison {
        try await manager.compare(first, second)
    }
}
