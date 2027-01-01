import SwiftUI
import BlackBoxApplication

struct NetworkExplorer: View {
    let api: BlackBoxApplication.BlackBox
    @Environment(Library.self) private var library
    @Environment(Navigation.self) private var route
    @State private var model = ExplorerModel()

    var body: some View {
        let rows = library.readable
        let id = rows.first(where: { $0.id == route.focus })?.id ?? rows.first?.id
        VStack(spacing: 14) {
            HStack {
                Picker("Experiment", selection: Binding(get: { id }, set: { route.focus = $0 })) {
                    ForEach(rows, id: \.id) { row in Text(row.name ?? "").tag(Optional(row.id)) }
                }.fixedSize()
                if id == library.exampleID { Text("Bundled example").overline() }
                Spacer()
                Button(model.limit == 8 ? "Expand layers" : "Compact layers") { model.resize() }
                    .disabled(model.snapshot == nil)
                Button("Inspector", systemImage: "sidebar.right") { model.inspector.toggle() }.labelStyle(.iconOnly)
            }
            Divider()
            if let snapshot = model.snapshot {
                Playback(snapshot: snapshot, model: model)
                NetworkCanvas(snapshot: snapshot, model: model)
                Divider()
                HStack {
                    Label("Positive", systemImage: "plus").foregroundStyle(Lab.positive)
                    Label("Negative", systemImage: "minus").foregroundStyle(Lab.negative)
                    Spacer()
                    Text("Select a node or line. Thicker lines carry larger weights.")
                }.font(.callout).foregroundStyle(.secondary)
            } else if model.failed || id == nil {
                ContentUnavailableView("No readable experiments", systemImage: "tray")
            } else { Spacer(); ProgressView(); Spacer() }
        }
        .padding(18)
        .task(id: id) {
            if let id { await model.open(id, api: api) }
        }
        .inspector(isPresented: $model.inspector) {
            if let view = model.snapshot {
                LayerInspector(snapshot: view, model: model)
                    .background(Color(nsColor: .windowBackgroundColor))
                    .inspectorColumnWidth(min: 245, ideal: 272, max: 350)
            }
        }
    }
}

struct LayerInspector: View {
    let snapshot: NetworkSnapshot
    let model: ExplorerModel

    var body: some View {
        let item = model.probe
        let layer = item.layer
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Inspector").font(.title2.bold())
                Picker("Layer", selection: Binding(get: { layer }, set: { model.select($0,0) })) {
                    ForEach(snapshot.names.indices, id: \.self) { i in
                        Text("\(i) · \(snapshot.names[i])").tag(i)
                    }
                }
                Stepper("Neuron \(item.unit+1) of \(snapshot.widths[layer])",
                        value: Binding(get: { item.unit }, set: { model.select(layer,$0,from:item.source) }),
                        in: 0...(snapshot.widths[layer]-1))
                if let value = model.value(layer, item.unit), let trace = model.trace {
                    if layer == 0 {
                        LabeledContent("Raw input", value: String(trace.rawInput[item.unit]))
                        LabeledContent("Normalized", value: String(value))
                    } else {
                        LabeledContent("Weighted sum + bias", value: trace.preactivations[layer-1][item.unit].readout)
                        LabeledContent("Activation", value: String(value))
                            .help("The signal sent to the next layer.")
                    }
                } else { Text("Step to this layer to reveal its values.").overline() }
                if let trace = model.trace, layer <= model.step {
                    ActivationDistribution(trace: trace, layer: layer)
                }
                if layer > 0 {
                    let matrix = snapshot.weights[layer-1]
                    LabeledContent("Bias", value: matrix.biases[item.unit].readout)
                        .help("A constant added before activation.")
                    Divider()
                    WeightMap(matrix: matrix, model: model)
                    let source = item.source ?? 0
                    Stepper("From neuron \(source+1)",
                            value: Binding(get: { source }, set: { model.select(layer,item.unit,from:$0) }),
                            in: 0...(matrix.rows-1))
                    let weight = matrix.weights[source*matrix.columns+item.unit]
                    LabeledContent("Weight", value: String(weight))
                        .foregroundStyle(weight < 0 ? Lab.negative : Lab.positive)
                        .help("A multiplier for this incoming signal.")
                    if let x = model.value(layer-1, source) {
                        Text("Signal × weight").overline()
                        Text("\(x.readout) × \(weight.readout) = \((Double(x)*Double(weight)).formatted(.number.precision(.fractionLength(4))))")
                            .font(.callout.monospacedDigit())
                            .help("One term in the weighted sum. Values are rounded for display.")
                    }
                }
            }.monospacedDigit().padding(18)
        }
    }
}
