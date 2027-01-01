import ExperimentRecords

public enum Diagnosis: String, CaseIterable, Sendable {
    case overfitting, unstableLoss, stalledLoss, imbalance, confusion
}

public enum Confidence: String, Sendable {
    case observed, possible, insufficient
}

/// 只保存可复核的输入数值。面向用户的英文文案由应用根据标识映射。
public enum Evidence: Sendable, Equatable {
    case epochs([Observation])
    case learningRate(Float)
    case classCounts([Int])
    case validationCounts([Int])
    case misclassified(actual: Int, predicted: Int, count: Int, total: Int)
    case historyCount(Int)
    case incomplete
    case invalidData
}

public struct Finding: Equatable, Sendable {
    public let diagnosis: Diagnosis
    public let descriptionKey: String
    public let evidence: [Evidence]
    public let confidence: Confidence
    public let suggestionKey: String
}

public struct DiagnosisReport: Equatable, Sendable {
    public let experimentID: String
    public let findings: [Finding]
}

public enum Researcher {
    public static func analyze(_ record: ExperimentSummary) -> DiagnosisReport {
        var findings: [Finding] = []
        func add(_ kind: Diagnosis, _ level: Confidence, _ evidence: [Evidence], _ suggestion: String) {
            findings.append(Finding(diagnosis: kind, descriptionKey: kind.rawValue + "." + level.rawValue,
                                    evidence: evidence, confidence: level, suggestionKey: suggestion))
        }
        let relevant = Diagnosis.allCases.filter {
            record.classification || ($0 != .imbalance && $0 != .confusion)
        }
        guard record.completed else {
            for kind in relevant { add(kind, .insufficient, [.incomplete], "finishExperiment") }
            return DiagnosisReport(experimentID: record.id, findings: findings)
        }
        let curve = record.curve
        let valid = record.learningRate.isFinite && record.learningRate > 0 &&
            curve.enumerated().allSatisfy { i, row in
                row.epoch == i+1 && row.trainingLoss.isFinite && row.trainingLoss >= 0 &&
                row.validationLoss.isFinite && row.validationLoss >= 0 &&
                [row.trainingAccuracy,row.validationAccuracy].allSatisfy { value in
                    if let value { return record.classification && (0...1).contains(value) }
                    return !record.classification
                }
            }
        if valid && curve.count >= 3 {
            let tail = Array(curve.suffix(3))
            let gap = tail.allSatisfy { row in
                let lossGap = row.validationLoss > 1.5 * row.trainingLoss &&
                    row.validationLoss - row.trainingLoss >= 0.02
                if let a = row.trainingAccuracy, let b = row.validationAccuracy {
                    return a - b >= 0.15 || lossGap
                }
                return lossGap
            }
            if gap { add(.overfitting, .possible, [.epochs(tail)], "compareL2OrSmallerNetwork") }
        } else {
            add(.overfitting, .insufficient, [valid ? .historyCount(curve.count) : .invalidData], "checkHistory")
        }

        if valid && curve.count >= 6 {
            let window = Array(curve.suffix(6))
            let losses = window.map { Double($0.trainingLoss) }
            let changes = zip(losses.dropFirst(), losses).map { $0 - $1 }
            let peak = losses.max() ?? 0
            // 只有反转两侧都超过噪声门槛才计数，首次大幅下降不能放大后续微小摆动。
            let threshold = max(0.001, peak * 0.05)
            let signs = zip(changes.dropFirst(), changes).filter {
                abs($0) >= threshold && abs($1) >= threshold && $0 * $1 < 0
            }.count
            let low = losses.min() ?? 0
            let swings = signs >= 3 && peak-low >= max(0.05, peak*0.35)
            let growing = changes.suffix(3).allSatisfy { $0 > 0 } &&
                losses[5] >= max(losses[2]*1.8, losses[2]+0.05)
            let evidence: [Evidence] = [.epochs(window), .learningRate(record.learningRate)]
            if swings || growing {
                add(.unstableLoss, .possible, evidence, "checkScalingAndTryLowerRate")
            } else if low >= 0.01 && peak-low <= max(1e-5, peak*0.01) {
                add(.stalledLoss, .possible, evidence, "checkInitializationAndRate")
            }
        } else {
            for kind in [Diagnosis.unstableLoss, .stalledLoss] {
                add(kind, .insufficient, [valid ? .historyCount(curve.count) : .invalidData], "checkHistory")
            }
        }

        if record.classification {
            let counts = record.classCounts
            let size = counts.count
            let usable = valid && !curve.isEmpty && (size == 2 || size == 10)
                && counts.allSatisfy { $0 >= 0 } && counts.contains { $0 > 0 }
            if usable, let minCount = counts.min(), let maxCount = counts.max(), maxCount >= 5 {
                if Double(maxCount) >= 3 * Double(minCount) {
                    add(.imbalance, .observed, [.classCounts(counts)], "reviewClassCoverage")
                }
            } else {
                add(.imbalance, .insufficient, [.classCounts(counts)], "checkLabels")
            }
            let matrix = record.confusion
            let totals = matrix.compactMap { row -> Int? in
                guard row.count == size else { return nil }
                var total = 0
                for n in row {
                    guard n >= 0, n <= Int.max-total else { return nil }
                    total += n
                }
                return total
            }
            if usable && matrix.count == size && totals.count == size {
                for (i,row) in matrix.enumerated() where totals[i] >= 5 {
                    let total = totals[i]
                    for j in row.indices where j != i && row[j] >= 2 && Double(row[j])/Double(total) >= 0.25 {
                        add(.confusion, .observed,
                            [.misclassified(actual: i, predicted: j, count: row[j], total: total)],
                            "inspectConfusedExamples")
                    }
                }
                if totals.contains(where: { $0 < 5 }) {
                    add(.confusion, .insufficient, [.validationCounts(totals)], "collectValidationExamples")
                }
            } else {
                add(.confusion, .insufficient, [.invalidData], "checkConfusionMatrix")
            }
        }
        return DiagnosisReport(experimentID: record.id, findings: findings)
    }
}
