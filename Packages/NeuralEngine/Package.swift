// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "NeuralEngine",
    products: [.library(name: "NeuralEngine", targets: ["NeuralEngine"])],
    targets: [
        .target(name: "NeuralEngine"),
        .testTarget(name: "NeuralEngineTests", dependencies: ["NeuralEngine"])
    ]
)
