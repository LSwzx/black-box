import Testing
import ExperimentRecords
import ResearchCore

private func report(_ losses: [Float], gap: Bool = false, completed: Bool = true,
                    counts: [Int] = [20,20], matrix: [[Int]] = [[8,0],[0,8]]) -> DiagnosisReport {
    let curve = losses.enumerated().map { i, loss in
        Observation(epoch: i+1, trainingLoss: loss, validationLoss: gap ? loss+1 : loss,
                    trainingAccuracy: 0.95, validationAccuracy: gap ? 0.6 : 0.95)
    }
    let summary = ExperimentSummary(id: "case", completed: completed, classification: true,
        learningRate: 0.02, curve: curve, classCounts: counts, confusion: matrix)
    return Researcher.analyze(summary)
}

@Test func noFalseAlarm() {
    let good = report([1,0.7,0.5,0.4,0.2,0.1])
    #expect(good.findings.isEmpty)
    #expect(report(Array(repeating: 0.00001, count: 6)).findings.isEmpty)
}

@Test func generalizationGap() throws {
    let r = report([1,0.7,0.5,0.4,0.2,0.1], gap: true)
    let f = try #require(r.findings.first)
    #expect(f.diagnosis == .overfitting && f.confidence == .possible)
    guard case .epochs(let tail) = f.evidence.first else { Issue.record("epochs"); return }
    #expect(tail.map(\.epoch) == [4,5,6])
    #expect(tail.last?.validationAccuracy == 0.6)
}

@Test func oscillationAndGrowth() {
    for x: [Float] in [[1,3,1,3,1,3],[1,1,1,2,3,4]] {
        let r = report(x)
        #expect(r.findings.map(\.diagnosis) == [.unstableLoss])
        #expect(r.findings[0].evidence.contains(.learningRate(0.02)))
        #expect(r.findings[0].confidence == .possible)
    }
}

@Test func stalledAndRegression() {
    let curve = (1...6).map { Observation(epoch: $0, trainingLoss: 1, validationLoss: 1) }
    let r = Researcher.analyze(ExperimentSummary(id: "r", completed: true, classification: false,
                                                learningRate: 0.001, curve: curve))
    #expect(r.findings.map(\.diagnosis) == [.stalledLoss])
    #expect(r.findings[0].confidence == .possible)
}

@Test func distributionAndDirection() {
    let r = report([1,0.8,0.7,0.6,0.5,0.4], counts: [30,5], matrix: [[6,4],[1,9]])
    #expect(r.findings.map(\.diagnosis) == [.imbalance,.confusion])
    #expect(r.findings[0].evidence == [.classCounts([30,5])])
    #expect(r.findings[1].evidence == [.misclassified(actual: 0, predicted: 1, count: 4, total: 10)])
    #expect(r.findings.allSatisfy { $0.confidence == .observed && !$0.suggestionKey.isEmpty })
}

@Test func insufficientEvidence() {
    for r in [report([], completed: false), report([1], counts: [], matrix: []),
              report([.nan], matrix: [[0,1],[1,0]])] {
        #expect(!r.findings.isEmpty)
        #expect(r.findings.allSatisfy { $0.confidence == .insufficient && !$0.evidence.isEmpty })
    }
}

@Test func malformedMatrix() {
    for matrix in [[[Int.max,1],[0,5]], [[-1,4],[5,0]], [[0,0],[0,2]]] {
        let result = report([1,0.8,0.7,0.6,0.5,0.4], matrix: matrix)
        #expect(result.findings.map(\.confidence) == [.insufficient])
    }
}

@Test func smallNoiseIsNotOscillation() {
    let losses: [Float] = [1, 0.1000, 0.1001, 0.1000, 0.1001, 0.1000]
    let curve = losses.enumerated().map {
        Observation(epoch: $0 + 1, trainingLoss: $1, validationLoss: $1)
    }
    let summary = ExperimentSummary(id: "noise", completed: true, classification: false,
                                    learningRate: 0.001, curve: curve)
    #expect(Researcher.analyze(summary).findings.isEmpty)
    #expect(report(losses).findings.isEmpty)
}

@Test func insufficientCountsDoNotConfirmImbalance() {
    for caseReport in [report([1,1,1], counts: [1,3]), report([], counts: [0,20]),
                       report([.nan], counts: [100,1]), report([1], counts: [0,0])] {
        #expect(caseReport.findings.contains { $0.diagnosis == .imbalance && $0.confidence == .insufficient })
        #expect(!caseReport.findings.contains { $0.confidence == .observed })
    }
}
