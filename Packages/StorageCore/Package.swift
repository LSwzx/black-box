// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "StorageCore",
    platforms: [.macOS(.v13), .iOS(.v16)],
    products: [.library(name: "StorageCore", targets: ["StorageCore"])],
    dependencies: [],
    targets: [
        .target(name: "StorageCore"),
        .testTarget(name: "StorageCoreTests", dependencies: ["StorageCore"], swiftSettings: [
            // 保留 Windows 测试发现所依赖的 DLL 锚点。
            .unsafeFlags(["-disable-cmo"], .when(platforms: [.windows], configuration: .release))
        ])
    ]
)
