import Testing
@testable import NeuralEngine

func matrix(_ rows: Int, _ cols: Int, _ data: [Float]) throws -> Tensor {
    try Tensor(shape: .matrix(rows: rows, columns: cols), values: data)
}
func vector(_ data: [Float]) throws -> Tensor {
    try Tensor(shape: .vector(data.count), values: data)
}

@Test func matrixMath() throws {
    var a = try matrix(2, 3, [1,2,3,4,5,6])
    let b = try matrix(3, 2, [1,2,3,4,5,6])
    #expect(try a.value(row: 1, column: 0) == 4)
    #expect(try a.matmul(b).values == [22,28,49,64])
    #expect(try a.transposed().values == [1,4,2,5,3,6])
    #expect(try a.transposed().transposed() == a)
    #expect(try a.addingBias(vector([1,2,3])).sumRows().values == [7,11,15])
    try a.set(9, row: 0, column: 2)
    #expect(try a.value(row: 0, column: 2) == 9)
}
@Test func elementMath() throws {
    var a = try vector([1,-2])
    let b = try vector([3,4])
    #expect(try a.adding(b).values == [4,2])
    #expect(try a.subtracting(b).values == [-2,-6])
    #expect(try a.multiplyingElements(by: b).values == [3,-8])
    #expect(try a.scaled(by: 2).divided(by: 2).adding(1).subtracting(1) == a)
    try a.set(3, at: 1)
    #expect(try a.value(at: 1) == 3)
}
@Test func invalidTensor() throws {
    let a = try matrix(1, 2, [1,2])
    #expect(throws: EngineError.self) { try matrix(Int.max, 2, []) }
    #expect(throws: EngineError.self) { try vector([]) }
    #expect(throws: EngineError.self) { try matrix(1, 2, [0]) }
    #expect(throws: EngineError.self) { try a.matmul(a) }
    #expect(throws: EngineError.self) { try a.adding(vector([1,2])) }
    #expect(throws: EngineError.self) { try a.value(row: -1, column: 1) }
    #expect(throws: EngineError.self) { try a.value(row: 0, column: 2) }
    #expect(throws: EngineError.self) { try a.divided(by: 0) }
    #expect(throws: EngineError.self) { try a.scaled(by: .greatestFiniteMagnitude) }
    #expect(throws: EngineError.self) { try vector([.nan]) }
}
