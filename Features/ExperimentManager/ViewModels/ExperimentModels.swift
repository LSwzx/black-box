import BlackBoxApplication
import Foundation
import Observation

@MainActor @Observable
final class ExperimentListModel {
    var query = ""

    func matching(_ rows: [LibraryRow]) -> [LibraryRow] {
        let search = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return search.isEmpty ? rows : rows.filter { ($0.name ?? "").localizedCaseInsensitiveContains(search) }
    }
}

@MainActor @Observable
final class ExperimentDetailModel {
    private(set) var record: Experiment?
    private(set) var failed = false

    func load(_ id: UUID, from api: Experiments) async {
        record = nil
        failed = false
        do {
            let value = try await api.detail(id)
            guard !Task.isCancelled else { return }
            record = value
        } catch {
            if !Task.isCancelled { failed = true }
        }
    }
}

extension Preset {
    var title: String {
        switch self {
        case .points: "Binary Points"
        case .noisyPoints: "Noisy Points"
        case .sine: "Sine Wave"
        case .mnist: "MNIST Digits"
        @unknown default: "Unknown dataset"
        }
    }
}

extension Experiment {
    var optimizerTitle: String {
        switch config.training.optimizer {
        case .adam: "Adam"
        case .sgd: "SGD"
        @unknown default: "Unknown"
        }
    }
}
