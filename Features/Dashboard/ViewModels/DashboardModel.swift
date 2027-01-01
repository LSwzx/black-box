import BlackBoxApplication
import Foundation
import Observation

@MainActor @Observable
final class DashboardModel {
    private(set) var latest: Experiment?
    private(set) var failed = false

    func load(_ id: UUID?, from api: Experiments) async {
        latest = nil
        failed = false
        guard let id else { return }
        do {
            let record = try await api.detail(id)
            if !Task.isCancelled { latest = record }
        } catch {
            if !Task.isCancelled { failed = true }
        }
    }
}
