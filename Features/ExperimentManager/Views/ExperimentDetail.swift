import SwiftUI
import BlackBoxApplication

struct ExperimentDetail: View {
    let id: UUID
    let api: Experiments
    @State private var model = ExperimentDetailModel()

    var body: some View {
        Group {
            if let record = model.record {
                Form {
                    LabeledContent("Dataset", value: record.config.dataset.title)
                    LabeledContent("Optimizer", value: record.optimizerTitle)
                    LabeledContent("Epochs", value: "\(record.history.count) / \(record.config.training.epochs)")
                }.formStyle(.grouped).navigationTitle(record.name)
            } else if model.failed {
                ContentUnavailableView("Could not load this experiment", systemImage: "exclamationmark.triangle")
            } else { ProgressView() }
        }.task(id: id) { await model.load(id, from: api) }
    }
}
