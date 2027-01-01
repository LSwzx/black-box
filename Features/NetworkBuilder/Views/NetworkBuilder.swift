import SwiftUI
import BlackBoxApplication

struct NetworkBuilder: View {
    let api: Experiments
    @State private var model = BuilderModel()
    @Environment(Navigation.self) private var route
    @Environment(Library.self) private var library

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("Build a network").font(.title.bold())
                Text("Choose a dataset, then adjust the layers. Training starts separately.").overline()
                Divider()
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: 32) {
                        inputs.frame(minWidth: 385, maxWidth: 440)
                        preview.frame(minWidth: 320)
                    }
                    VStack(spacing: 20) { inputs; preview }
                }
                Divider()
                HStack {
                    if model.trimmed.count > 100 { Text("Use up to 100 characters.").foregroundStyle(.orange) }
                    if let error = model.error { Text(LocalizedStringKey(error)).foregroundStyle(.red) }
                    Spacer()
                    Button("Create Experiment") {
                        Task {
                            guard let id = await model.create(using: api) else { return }
                            await library.refresh()
                            route.show(.library, experiment: id)
                            route.path = [id]
                        }
                    }.buttonStyle(.borderedProminent).controlSize(.large)
                        .keyboardShortcut(.defaultAction).disabled(!model.valid)
                }
            }.padding(Lab.inset).disabled(model.saving)
        }
    }

    private var inputs: some View {
        Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 17) {
            GridRow {
                Text("Name")
                TextField("Experiment name", text: $model.name).textFieldStyle(.roundedBorder)
            }
            GridRow {
                Text("Dataset")
                Picker("Dataset", selection: $model.preset) {
                    ForEach(Preset.allCases, id: \.self) { preset in Text(LocalizedStringKey(preset.title)).tag(preset) }
                }.labelsHidden().help("Changing the dataset restores its default network.")
            }
            GridRow {
                Text("Hidden layers")
                Stepper("\(model.count)", value: $model.count, in: 1...3)
                    .help("Hidden layers transform the inputs before the final prediction.")
            }
            ForEach(0..<model.count, id: \.self) { index in
                GridRow {
                    Text("Hidden \(index+1)")
                    HStack {
                        Stepper("\(model.widths[index]) units", value: $model.widths[index], in: 4...64)
                        Picker("Activation", selection: $model.activations[index]) {
                            Text("ReLU").tag("relu")
                            Text("Tanh").tag("tanh")
                            Text("Sigmoid").tag("sigmoid")
                        }.labelsHidden().help("Transforms the weighted sum into a signal.")
                    }
                }
            }
            GridRow {
                Text("Epoch")
                Stepper("\(model.epochs)", value: $model.epochs, in: 1...120)
                    .help("One epoch is a full pass over the training data.")
            }
        }
    }

    @ViewBuilder private var preview: some View {
        if let config = model.config {
            VStack(alignment: .leading, spacing: 12) {
                Text("Network preview").font(.headline)
                NetworkSketch(widths: config.widths).frame(height: 195)
                Text("Layer sizes are shown below each column. Wide layers are condensed.").overline()
                Text("\(config.training.epochs) epochs   ·   Batch size \(config.training.batchSize)")
                    .help("A batch is the group of samples used for one weight update.")
            }
        }
    }
}
