import BlackBoxApplication
import Foundation
import Observation

@MainActor @Observable
final class ResearcherModel {
    var selection: UUID?
    private(set) var report: Report?
    private(set) var failed = false

    func diagnose(_ id: UUID, using api: Analysis) async {
        report = nil
        failed = false
        do {
            let result = try await api.diagnose(id)
            if !Task.isCancelled { report = result }
        } catch {
            if !Task.isCancelled { failed = true }
        }
    }
}

extension Suggestion {
    var heading: String {
        switch diagnosis {
        case .overfitting: "Overfitting"
        case .unstableLoss: "Unstable loss"
        case .stalledLoss: "Stalled loss"
        case .imbalance: "Class imbalance"
        case .confusion: "Class confusion"
        @unknown default: "Observation"
        }
    }

    var advice: String {
        switch suggestionKey {
        case "compareL2OrSmallerNetwork": "Compare a smaller network or add L2 regularization."
        case "checkScalingAndTryLowerRate": "Check input scaling and try a lower learning rate."
        case "checkInitializationAndRate": "Review the initialization and learning rate."
        case "reviewClassCoverage": "Review how many examples each class has."
        case "checkLabels": "Check the dataset labels."
        case "inspectConfusedExamples": "Inspect examples from classes the network mixes up."
        case "collectValidationExamples": "Collect more validation examples for each class."
        case "checkConfusionMatrix": "Check the confusion matrix."
        case "finishExperiment": "Complete training before reviewing this experiment."
        default: "Check whether the saved history contains enough epochs."
        }
    }
}
