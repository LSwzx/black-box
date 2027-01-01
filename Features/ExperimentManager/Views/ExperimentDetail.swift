import SwiftUI
import BlackBoxApplication

struct ExperimentDetail: View {
    let id: UUID
    let api: Experiments
    @State private var model = ExperimentDetailModel()
    @Environment(Navigation.self) private var route

    var body: some View {
        Group {
            if let record = model.record {
                ScrollView {
                    VStack(alignment: .leading, spacing: 22) {
                        HStack {
                            Text(record.name).font(.largeTitle.bold()).textSelection(.enabled)
                            Spacer()
                            StatusLabel(status: record.status.rawValue)
                        }
                        NetworkPanel(widths: record.config.widths) {
                            VStack(alignment: .leading, spacing: 14) {
                                Text("Network architecture").overline()
                                Text(LocalizedStringKey(record.config.dataset.title)).font(.title.bold())
                                Text(record.config.training.network.hidden.map { "\($0.width) × \($0.activation.rawValue.uppercased())" }
                                    .joined(separator: "   →   ")).font(.headline)
                                Text("Created \(record.created, format: .dateTime.month().day().year())")
                                    .foregroundStyle(.secondary)
                            }
                        }
                        HStack(alignment: .top, spacing: 16) {
                            VStack(alignment: .leading, spacing: 14) {
                                Text("Configuration").font(.title3.bold())
                                LabeledContent("Optimizer") { Text(LocalizedStringKey(record.optimizerTitle)) }
                                LabeledContent("Batch size", value: String(record.config.training.batchSize))
                                LabeledContent("Seed", value: String(record.config.training.seed))
                            }.padding(20).frame(maxWidth: .infinity, alignment: .leading)
                            VStack(alignment: .leading, spacing: 14) {
                                Text("Training").font(.title3.bold())
                                LabeledContent("Saved epochs", value: "\(record.history.count) / \(record.config.training.epochs)")
                                if let last = record.finalMetrics {
                                    LabeledContent("Training loss", value: last.training.dataLoss,
                                                   format: .number.precision(.fractionLength(4)))
                                    LabeledContent("Validation loss", value: last.validation.dataLoss,
                                                   format: .number.precision(.fractionLength(4)))
                                } else { Text("No training results yet.").foregroundStyle(.secondary) }
                            }.padding(20).frame(maxWidth: .infinity, alignment: .leading)
                        }
                        HStack {
                            Button("Explore Network", systemImage: Page.explore.icon) { route.show(.explore, experiment: id) }
                                .buttonStyle(.borderedProminent)
                            Button("Training Monitor", systemImage: Page.monitor.icon) { route.show(.monitor, experiment: id) }
                            Button("Researcher", systemImage: Page.researcher.icon) { route.show(.researcher, experiment: id) }
                        }.controlSize(.large)
                    }.padding(Lab.inset)
                }.navigationTitle(record.name)
            } else if model.failed {
                ContentUnavailableView("Could not load this experiment", systemImage: "exclamationmark.triangle")
            } else { ProgressView() }
        }.task(id: id) { await model.load(id, from: api) }
    }
}
