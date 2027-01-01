import SwiftUI
import BlackBoxApplication

struct ResearcherView: View {
    let api: Analysis
    @Environment(Navigation.self) private var route
    @Environment(Library.self) private var library
    @State private var model = ResearcherModel()
    var body: some View {
        ExperimentPicker(selection: $model.selection, title: "Researcher") { id in
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    if library.exampleID == id { Text("Bundled example").overline() }
                    Button("Explore Network", systemImage: Page.explore.icon) { route.show(.explore, experiment: id) }
                    Button("Training Monitor", systemImage: Page.monitor.icon) { route.show(.monitor, experiment: id) }
                }
                Label("Offline analysis · Suggestions never change your experiment.", systemImage: "sparkles")
                    .foregroundStyle(.secondary)
                if let report = model.report {
                    if report.findings.isEmpty {
                        Text("No issues detected by the offline checks.")
                    } else if report.findings.allSatisfy({ $0.suggestionKey == "finishExperiment" }) {
                        ContentUnavailableView("Training incomplete", systemImage: "hourglass",
                            description: Text("Choose a completed experiment to review its results."))
                    } else {
                        ForEach(Array(report.findings.enumerated()), id: \.offset) { _, item in
                            Divider()
                            VStack(alignment: .leading, spacing: 8) {
                                Text(LocalizedStringKey(item.confidence == .insufficient ? "Insufficient evidence" : item.confidence.rawValue.capitalized))
                                    .font(.headline)
                                Text(LocalizedStringKey(item.heading)).font(.title2.bold())
                                Text(LocalizedStringKey(item.advice))
                            }.padding(.vertical, 6).frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                } else if model.failed { Text("This experiment could not be analyzed.") }
                else { ProgressView() }
            }.task(id: id) { await model.diagnose(id, using: api) }
        }
    }
}
