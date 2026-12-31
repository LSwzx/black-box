public enum EngineError: Error, Equatable, Sendable {
    case invalid(String)
    case mismatch(Shape, Shape)
    case index(Int, limit: Int)
    case nonFinite(String)
    case invalidSnapshot(String)
    case invalidPhase
}

@discardableResult
func finite(_ x: Float, _ operation: String) throws -> Float {
    guard x.isFinite else { throw EngineError.nonFinite(operation) }
    return x
}

public enum Shape: Equatable, Codable, Sendable {
    case vector(Int)
    case matrix(rows: Int, columns: Int)
}
