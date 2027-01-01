import SwiftUI
import BlackBoxApplication

struct Playback: View {
    let snapshot: NetworkSnapshot
    @Bindable var model: ExplorerModel
    @Environment(\.accessibilityReduceMotion) private var reducedMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Picker("Sample", selection: $model.sampleID) {
                    ForEach(snapshot.charts.sampleIDs, id: \.self) { id in
                        Text("#\(id)").tag(Optional(id))
                    }
                }.fixedSize().help("Real inputs from the training split.")
                if let id = model.sampleID, let index = snapshot.charts.sampleIDs.firstIndex(of: id) {
                    Button("Next sample", systemImage: "chevron.right") {
                        let ids = snapshot.charts.sampleIDs
                        model.sampleID = ids[(index+1) % ids.count]
                    }.labelStyle(.iconOnly).help("Next sample")
                }
                Spacer()
                Button {
                    if model.finished { model.reset() }
                    model.playing.toggle()
                } label: {
                    Label(model.playing ? "Pause" : "Run", systemImage: model.playing ? "pause.fill" : "play.fill")
                }.buttonStyle(.borderedProminent).disabled(model.trace == nil)
                Button("Step", systemImage: "forward.end.fill") {
                    model.playing = false
                    model.advance()
                }.disabled(model.trace == nil || model.finished)
                Button("Reset", systemImage: "arrow.counterclockwise") { model.reset() }
            }
            HStack {
                if let trace = model.trace {
                    if model.finished {
                        Label("Prediction", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                        switch trace.prediction {
                        case .category(let label): Text("Class \(label)").bold()
                        case .value(let value): Text(String(value)).bold()
                        @unknown default: EmptyView()
                        }
                    } else if model.step == 0 {
                        Text("Input").bold()
                        if trace.rawInput.count <= 2 {
                            Text(trace.rawInput.map(\.readout).joined(separator: " , ")).monospacedDigit()
                        } else { Text("\(trace.rawInput.count) pixels") }
                    } else if model.step == trace.layers.count - 1 {
                        Text("Output").bold()
                    } else { Text("Hidden \(model.step)").bold() }
                    Spacer()
                    Text("Forward replay · \(model.step) / \(trace.layers.count)").overline()
                        .help("One real forward pass, revealed layer by layer. No weights change.")
                } else if model.traceError {
                    Text("Sample unavailable")
                } else { ProgressView().controlSize(.small) }
            }.frame(minHeight: 20)
        }
        .task(id: model.sampleID) {
            if let id = model.sampleID { await model.loadSample(id, in: snapshot) }
        }
        .task(id: model.playing) {
            while model.playing && !Task.isCancelled {
                do { try await Task.sleep(for: .milliseconds(920)) } catch { return }
                if model.playing && !Task.isCancelled {
                    withAnimation(reducedMotion ? nil : .easeInOut(duration: 0.18)) { model.advance() }
                }
            }
        }
    }
}
