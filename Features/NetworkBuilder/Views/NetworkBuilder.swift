import SwiftUI
import BlackBoxApplication

struct NetworkBuilder: View {
    let api: Experiments
    @State private var model = BuilderModel()
    @Environment(Navigation.self) private var route
    @Environment(Library.self) private var library

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 21) {
                Text("New experiment").font(.largeTitle.bold())
                Text("Choose a preset to save a small network on this Mac. Training won’t start automatically.")
                    .foregroundStyle(.secondary)
                if let config = model.config {
                    NetworkPanel(widths: config.widths) {
                        VStack(alignment: .leading, spacing: 14) {
                            Text("Network preview").overline().foregroundStyle(.white.opacity(0.7))
                            Text(LocalizedStringKey(model.preset.title)).font(.title.bold())
                            Text(config.training.network.hidden.map { "\($0.width) × \($0.activation.rawValue.uppercased())" }
                                .joined(separator: "   →   ")).font(.headline)
                            Text("\(config.training.epochs) epochs   ·   Batch size \(config.training.batchSize)")
                                .foregroundStyle(.white.opacity(0.75))
                        }
                    }
                }
                VStack(spacing: 18) {
                    LabeledContent("Name") {
                        TextField("Experiment name", text: $model.name)
                            .labelsHidden().textFieldStyle(.roundedBorder).frame(maxWidth: 340)
                    }
                    Divider()
                    Picker("Dataset", selection: $model.preset) {
                        ForEach(Preset.allCases, id: \.self) { preset in Text(LocalizedStringKey(preset.title)).tag(preset) }
                    }.pickerStyle(.segmented)
                }.padding(22).surface().controlSize(.large)
                HStack {
                    if model.trimmed.count > 100 { Text("Use up to 100 characters.").foregroundStyle(.orange) }
                    if let error = model.error { Text(LocalizedStringKey(error)).foregroundStyle(.red) }
                    Spacer()
                    Button("Create Experiment") {
                        Task {
                            guard let id = await model.create(using: api) else { return }
                            await library.refresh()
                            route.show(.library)
                            route.path = [id]
                        }
                    }.buttonStyle(.borderedProminent).controlSize(.large)
                        .keyboardShortcut(.defaultAction).disabled(!model.valid)
                }
            }.padding(30).disabled(model.saving)
        }
    }
}
