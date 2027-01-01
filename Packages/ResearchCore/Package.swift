// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ResearchCore",
    platforms: [.macOS(.v13), .iOS(.v16)],
    products: [.library(name: "ResearchCore", targets: ["ResearchCore"])],
    dependencies: [.package(path: "../ExperimentCore")],
    targets: [
        .target(name: "ResearchCore", dependencies: [.product(name: "ExperimentRecords", package: "ExperimentCore")]),
        .testTarget(name: "ResearchCoreTests", dependencies: ["ResearchCore", .product(name: "ExperimentRecords", package: "ExperimentCore")], swiftSettings: [
            // 保留 Windows 测试发现所依赖的 DLL 锚点。
            .unsafeFlags(["-disable-cmo"], .when(platforms: [.windows], configuration: .release))
        ])
    ]
)
