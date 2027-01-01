import Testing
import NeuralEngine
@testable import ExperimentCore

@Test func localCatalog() throws {
    for source in BuiltIn.allCases {
        let demo = try ExperimentConfig.demo(source)
        let data = try source.load()
        let t = try Trainer(config: demo.training, dataset: data)
        #expect(t.partitions.training.count + t.partitions.validation.count + t.partitions.test.count == data.ids.count)
        if source == .mnist { #expect(t.partitions.test == Array(400..<500)) }
    }
    let demo = try ExperimentConfig.demo()
    #expect(throws: ExperimentError.wrongTask) { try ExperimentConfig(dataset: .sine, training: demo.training) }
}
