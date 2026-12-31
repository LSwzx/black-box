public struct Observation: Codable, Sendable, Equatable {
    public let epoch: Int
    public let trainingLoss: Float
    public let validationLoss: Float
    public let trainingAccuracy: Float?
    public let validationAccuracy: Float?

    public init(epoch: Int, trainingLoss: Float, validationLoss: Float,
                trainingAccuracy: Float? = nil, validationAccuracy: Float? = nil) {
        self.epoch = epoch
        self.trainingLoss = trainingLoss
        self.validationLoss = validationLoss
        self.trainingAccuracy = trainingAccuracy
        self.validationAccuracy = validationAccuracy
    }
}

public struct ExperimentSummary: Codable, Sendable, Equatable {
    public let id: String
    public let completed: Bool
    public let classification: Bool
    public let learningRate: Float
    public let curve: [Observation]
    public let classCounts: [Int]
    public let confusion: [[Int]]

    public init(id: String, completed: Bool, classification: Bool, learningRate: Float,
                curve: [Observation], classCounts: [Int] = [], confusion: [[Int]] = []) {
        self.id = id
        self.completed = completed
        self.classification = classification
        self.learningRate = learningRate
        self.curve = curve
        self.classCounts = classCounts
        self.confusion = confusion
    }
}
