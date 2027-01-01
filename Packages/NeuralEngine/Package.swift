// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "NeuralEngine",
    platforms: [.macOS(.v13), .iOS(.v16)],
    products: [.library(name: "NeuralEngine", targets: ["NeuralEngine"])],
    targets: [
        .target(name: "NeuralEngine"),
        .testTarget(name: "NeuralEngineTests", dependencies: ["NeuralEngine"], swiftSettings: [
            // Windows 发布模式需保留测试 DLL 的发现锚点。
            .unsafeFlags(["-disable-cmo"], .when(platforms: [.windows], configuration: .release))
        ])
    ]
)
