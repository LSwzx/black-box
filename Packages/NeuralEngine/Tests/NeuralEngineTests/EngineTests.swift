import Testing
@testable import NeuralEngine

@Test func rejectsNonFinite() throws {
    for x: Float in [.infinity, -.infinity, .nan] {
        #expect(throws: EngineError.nonFinite("input")) { try finite(x, "input") }
    }
    #expect(try finite(0, "input") == 0)
}
