// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ExperimentCore",
    platforms: [.macOS(.v13), .iOS(.v16)],
    products: [.library(name: "ExperimentCore", targets: ["ExperimentCore"]),
               .library(name: "ExperimentRecords", targets: ["ExperimentRecords"])],
    dependencies: [.package(path: "../NeuralEngine"), .package(path: "../StorageCore")],
    targets: [
        .target(name: "ExperimentRecords"),
        .target(name: "ExperimentCore", dependencies: ["ExperimentRecords", "NeuralEngine", "StorageCore"],
                resources: [.copy("Samples")]),
        .testTarget(name: "ExperimentCoreTests", dependencies: ["ExperimentCore"], swiftSettings: [
            // 保留 Windows 测试发现所依赖的 DLL 锚点。
            .unsafeFlags(["-disable-cmo"], .when(platforms: [.windows], configuration: .release))
        ])
    ]
)
