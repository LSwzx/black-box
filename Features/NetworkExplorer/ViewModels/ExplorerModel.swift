import BlackBoxApplication
import Foundation
import Observation

struct NetworkSnapshot: Sendable {
    let charts: BlackBoxApplication.Charts
    let weights: [LayerWeights]
    let names: [String]

    var widths: [Int] { [weights[0].rows] + weights.map(\.columns) }

    static func load(id: UUID, api: BlackBoxApplication.BlackBox) async throws -> Self {
        let record = try await api.experiments.detail(id)
        let view = try await api.analysis.inspect(id)
        let hidden = record.config.training.network.hidden
        var matrices = [LayerWeights]()
        for i in 0...hidden.count {
            try Task.checkCancellation()
            matrices.append(try await view.weights(layer: i))
        }
        return Self(charts: view, weights: matrices,
                    names: ["Input"] + hidden.map { $0.activation.rawValue.uppercased() } + ["Linear"])
    }
}

struct Probe: Equatable {
    var layer: Int
    var unit: Int
    var source: Int?
}

@Observable @MainActor
final class ExplorerModel {
    private(set) var snapshot: NetworkSnapshot?
    var probe = Probe(layer: 1, unit: 0)
    var offsets: [Int] = []
    var inspector = true
    var failed = false
    var limit = 8
    private(set) var trace: ForwardTrace?
    var sampleID: Int?
    var playing = false
    var step = 0
    var traceError = false
    var active: Int? { trace.map { min(step, $0.layers.count - 1) } }
    var finished: Bool { trace.map { step == $0.layers.count } ?? false }

    func value(_ layer: Int, _ unit: Int) -> Float? {
        guard let trace, layer <= step else { return nil }
        return trace.layers[layer].neuronValues[unit]
    }

    func reset() {
        playing = false
        step = 0
        probe = Probe(layer: 0, unit: 0)
        if !offsets.isEmpty { offsets[0] = 0 }
    }

    func advance() {
        guard trace != nil, !finished else { return }
        step += 1
        if finished { playing = false }
        else { probe = Probe(layer: step, unit: offsets[step]) }
    }

    func loadSample(_ id: Int, in snapshot: NetworkSnapshot) async {
        reset()
        trace = nil
        traceError = false
        do {
            let result = try await snapshot.charts.forwardTrace(sampleID: id)
            try Task.checkCancellation()
            trace = result
        } catch {
            if !Task.isCancelled { traceError = true }
        }
    }

    func open(_ id: UUID, api: BlackBoxApplication.BlackBox) async {
        snapshot = nil
        sampleID = nil
        trace = nil
        playing = false
        failed = false
        do {
            let view = try await NetworkSnapshot.load(id: id, api: api)
            try Task.checkCancellation()
            offsets = Array(repeating: 0, count: view.names.count)
            probe = Probe(layer: 1, unit: 0)
            snapshot = view
            sampleID = view.charts.sampleIDs.first
        } catch {
            if !Task.isCancelled { failed = true }
        }
    }

    func select(_ layer: Int, _ unit: Int, from source: Int? = nil) {
        guard let snapshot, snapshot.names.indices.contains(layer),
              (0..<snapshot.widths[layer]).contains(unit) else { return }
        if let source, layer == 0 || !(0..<snapshot.widths[layer-1]).contains(source) { return }
        playing = false
        if trace != nil { step = max(step, layer) }
        probe = Probe(layer: layer, unit: unit, source: source)
        offsets[layer] = unit / limit * limit
        if let source { offsets[layer - 1] = source / limit * limit }
        inspector = true
    }

    func resize() {
        limit = limit == 8 ? 64 : 8
        offsets = offsets.map { $0 / limit * limit }
        select(probe.layer, probe.unit, from: probe.source)
    }
}
