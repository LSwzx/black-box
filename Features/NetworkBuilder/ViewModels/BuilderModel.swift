import BlackBoxApplication
import Foundation
import Observation

@MainActor @Observable
final class BuilderModel {
    var name = ""
    var preset: Preset = .points
    var saving = false
    var error: String?

    var config: Configuration? { try? Configuration.demo(preset) }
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
