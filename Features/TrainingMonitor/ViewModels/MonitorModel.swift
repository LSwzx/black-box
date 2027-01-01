import BlackBoxApplication
import Foundation
import Observation

struct LossPoint: Identifiable {
    let epoch: Int
    let loss: Float
    var id: Int { epoch }
}

@MainActor @Observable
final class MonitorModel {
    var selection: UUID?
    private(set) var points: [LossPoint]?
    private(set) var failed = false

    func load(_ id: UUID, using api: Training) async {
        points = nil
        failed = false
        do {
            let history = try await api.history(id)
            guard !Task.isCancelled else { return }
            points = history.curve.map { LossPoint(epoch: $0.epoch, loss: $0.trainingLoss) }
        } catch {
            if !Task.isCancelled { failed = true }
        }
    }
}
