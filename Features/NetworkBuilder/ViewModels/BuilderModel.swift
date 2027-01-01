import BlackBoxApplication
import Foundation
import Observation

@MainActor @Observable
final class BuilderModel {
    var name = ""
    var preset: Preset = .points {
        didSet {
            guard let defaults = try? Configuration.demo(preset) else { return }
            let layers = defaults.training.network.hidden
            count = layers.count
            for i in widths.indices {
                let layer = layers[min(i, count-1)]
                widths[i] = layer.width
                activations[i] = layer.activation.rawValue
            }
            epochs = defaults.training.epochs
        }
    }
    var widths = [16,16,16]
    var activations = ["tanh","tanh","tanh"]
    var epochs = 30
    var count = 1
    var saving = false
    var error: String?

    var config: Configuration? {
        do {
            let base = try Configuration.demo(preset).training
            let layers = try (0..<count).map { i in
                try HiddenLayer(width: widths[i], activation: activations[i] == "relu" ? .relu :
                                 (activations[i] == "sigmoid" ? .sigmoid : .tanh))
            }
            let network = try Network(task: preset.task, hidden: layers)
            let training = try TrainingOptions(network: network, optimizer: base.optimizer, batchSize: base.batchSize,
                                               epochs: epochs, l2: base.l2, seed: base.seed, split: base.split)
            return try Configuration(dataset: preset, training: training)
        } catch { return nil }
    }
    var trimmed: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    var valid: Bool { (1...100).contains(trimmed.count) && config != nil && !saving }

    func create(using api: Experiments) async -> UUID? {
        guard valid, let config else { return nil }
        saving = true
        defer { saving = false }
        do {
            return try await api.create(name: trimmed, config: config)
        } catch {
            self.error = "Could not save the experiment. Check your storage and try again."
            return nil
        }
    }
}
