public enum EngineError: Error, Equatable, Sendable {
    case invalid(String)
    case mismatch(Shape, Shape)
    case index(Int, limit: Int)
    case nonFinite(String)
    case numericalFailure(epoch: Int, offset: Int, layer: Int?, operation: String)
    case layerFailure(index: Int, operation: String)
    case invalidSnapshot(String)
    case invalidPhase
}

func atLayer<T>(_ index: Int, _ operation: String, _ body: () throws -> T) throws -> T {
    do { return try body() }
    catch EngineError.nonFinite(let detail) {
        throw EngineError.layerFailure(index: index, operation: operation + "." + detail)
    }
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
