// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "BlackBoxApplication",
    platforms: [.macOS(.v13), .iOS(.v16)],
    products: [.library(name: "BlackBoxApplication", targets: ["BlackBoxApplication"])],
    dependencies: [
        .package(path: "../ExperimentCore"),
        .package(path: "../NeuralEngine"),
        .package(path: "../ResearchCore"),
        .package(path: "../StorageCore")
    ],
    targets: [
        .target(name: "BlackBoxApplication", dependencies: [
            "ExperimentCore", "NeuralEngine", "ResearchCore", "StorageCore"
        ]),
        .testTarget(name: "BlackBoxApplicationTests", dependencies: ["BlackBoxApplication"],
                    swiftSettings: [
                        .unsafeFlags(["-disable-cmo"], .when(platforms: [.windows], configuration: .release))
                    ])
    ]
)
