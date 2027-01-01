# StorageCore 的 Sendable 兼容性修复

2027-01-01 在提交 `872c48d` 基础上复核。macOS 27.3.1（26C91），Apple Silicon arm64，Xcode 27.3（27C47），Swift 6.4.4，iOS SDK 27.3。

**结论**　原编译错误已消除。macOS 构建、持久化回归、线程检测和 iOS 两种 SDK 编译均通过。Windows 回归及 iOS 设备运行尚未验证。

## 根因与调用链

修改前单独执行 `swift build --package-path Packages/StorageCore`，错误定位在 `FileStore.swift:32:17`。编译器指出，遵循 Sendable 的 FileStore 所存储的属性 fm 是非 Sendable 类型 FileManager。附加诊断指向 macOS 27.3 SDK 的 `NSFileManager.h:138`。旧代码用 `let` 固定了引用，但被引用的类没有向当前编译器声明可跨并发域传递。对文件操作加锁也无法改变该类型声明。

Windows 上的历史结果与 Foundation 实现差异相符。[Swift 6.4.4 开源 Foundation 的 SwiftFileManager.swift](https://github.com/swiftlang/swift-foundation/blob/swift-6.4.4-RELEASE/Sources/FoundationEssentials/FileManager/SwiftFileManager.swift#L235-L266) 在非系统框架实现中为 FileManager 声明了 `@unchecked Sendable`，并提供公开的无参构造器。Apple SDK 导入的对应类型没有该符合性。这里核对了上游源码，未检查实际 Windows 二进制。

BlackBoxApplication 通过 ExperimentManager 管理实验。该 actor 持有的 Repository 遵循 Sendable，且其值包含 FileStore。`ExperimentManager.list()` 使用 `Task.detached` 捕获仓储执行摘要读取，因此保留 FileStore 的受检查符合性有实际必要。实验会话、训练和失败记录仍归 actor 管理。仓储的可选观察闭包已经要求 Sendable，未向其传出文件管理器或文件句柄。

## 实现与安全边界

- [FileStore.swift](../../Packages/StorageCore/Sources/StorageCore/FileStore.swift) 删除存储属性 `fm`。实例仅保留不可变的标准化根目录 URL。私有 transaction 获取原有静态 NSLock 后创建独立的 `FileManager()`，同步传给非逃逸闭包和私有辅助函数，退出时通过 defer 解锁。初始化根目录也纳入同一事务。无跨任务保存的文件句柄、可变缓存或文件管理器。未使用并发检查豁免或更改编译选项。
- 进程内各实例共用同一把锁。保存时，从读取当前代、检查预期版本到写暂存目录、回读校验、同目录移动发布和清理旧代均处于一次临界区。加载、删除和隔离也各自在锁内完成。锁内没有 await 或外部业务回调。scan 先取目录名，再逐项调用 latestRevision，没有嵌套加锁，也不保证全库同一时刻的快照。
- 同步边界和公开 API 保持不变。JSON 记录、二进制快照、清单版本、长度与校验值检查、最新代及上一代保留策略均未改动。没有改动 ExperimentCore、NeuralEngine、BlackBoxApplication 或任何 Package.swift。
- [FileStoreTests.swift](../../Packages/StorageCore/Tests/StorageCoreTests/FileStoreTests.swift) 增加下述两项并发回归。文档变更为本报告及 [Mac 环境审计](../MAC_ENVIRONMENT_AUDIT.md)。后者在修改前已存在且未跟踪，保留此前的检查历史。

## 构建与回归结果

| 目标 | 实测结果 |
| --- | --- |
| macOS Debug 编译 | StorageCore、NeuralEngine、ExperimentCore、ResearchCore、BlackBoxApplication 均通过 |
| StorageCore | Debug 6/6，Release 6/6，Thread Sanitizer 6/6 |
| macOS 业务回归 | ExperimentCore Debug 35/35，BlackBoxApplication Debug 4/4 |
| macOS 联合测试 | Tests/Integration Release 5/5 |
| 跨进程恢复 | 第一个进程在第 1 轮以约定状态 73 中断。新进程恢复到第 30 轮，与从头训练的快照完全相等，退出码 0 |
| iOS Simulator 27.3，arm64 | StorageCore、BlackBoxApplication 均构建成功 |
| iOS 27.3 真机 SDK，arm64 | 两包均构建成功，关闭本次构建的代码签名，未安装到设备 |
| Windows | StorageCore Debug 与 Release、ExperimentCore 回归、联合测试均未运行 |

### 并发与完整性证据

1. `concurrentReadsDuringPublication` 每轮由另一个实例保存新代，四个任务读取同一实验，另一个任务读取不同实验并枚举目录。共 16 轮，核对每个读取结果的代号、JSON 和快照匹配，摘要代号不倒退，上一代内容可读。无效 JSON 写入失败后，最新代和备份保持逐字节相同。
2. `concurrentSaveAndDeleteRespectRevision` 对 16 个新实验分别用两个实例、同一预期代号并发保存与删除。每轮仅一个操作成功，另一方收到版本冲突。保存成功时验证新旧两代，删除成功时核对缺失状态。
3. 两项测试在开启 Thread Sanitizer 后另各重复 20 次，每项累计 320 轮竞争，均通过。已核对测试二进制链接线程检测运行库且 StorageCore 目标含检测插桩。未报告数据竞争，未观察到混代或备份丢失。测试覆盖了实际调度到的交错，无法穷尽所有时序。
4. 原测试覆盖重复保存、过时代号、残留暂存目录、路径阻塞、快照同长度篡改、缺失文件、未知版本和上一代读取。ExperimentCore 与联合测试另覆盖记录与二进制快照往返、重命名及删除、损坏恢复后续训、保存失败传播和备份保护。跨进程探针验证先退出再恢复。静态锁只协调单进程，未扩展到多进程同时写入或断电持久性保证。

### 复现方法

以下命令在仓库根目录执行。实测将构建产物放在独立的临时目录，重复运行时可用 `--scratch-path` 指定路径。

```sh
for p in StorageCore NeuralEngine ExperimentCore ResearchCore BlackBoxApplication; do
    swift build --package-path "Packages/$p"
done
swift test --package-path Packages/StorageCore -c debug
swift test --package-path Packages/StorageCore -c release
swift test --package-path Packages/StorageCore --sanitize=thread
swift test --package-path Packages/StorageCore --sanitize=thread --filter concurrent --maximum-repetitions 20 --repeat-until fail
swift test --package-path Packages/ExperimentCore
swift test --package-path Packages/BlackBoxApplication
swift test --package-path Tests/Integration -c release
bin=$(swift build --package-path Tests/Integration -c release --show-bin-path)
root=$(mktemp -d)
"$bin/InterruptionProbe" interrupt "$root"
test "$?" -eq 73 && "$bin/InterruptionProbe" resume "$root"
for p in StorageCore BlackBoxApplication; do
    (cd "Packages/$p" && xcodebuild -scheme "$p" -sdk iphonesimulator -destination 'generic/platform=iOS Simulator' -derivedDataPath "$(mktemp -d)" -disableAutomaticPackageResolution CODE_SIGNING_ALLOWED=NO ARCHS=arm64 build)
    (cd "Packages/$p" && xcodebuild -scheme "$p" -sdk iphoneos -destination 'generic/platform=iOS' -derivedDataPath "$(mktemp -d)" -disableAutomaticPackageResolution CODE_SIGNING_ALLOWED=NO ARCHS=arm64 build)
done
```

## 未完成项

- 本机 Parallels 的 Windows 11 登记状态为无效，虚拟机目录缺失。VMware 的 Windows 10 是 x86 客体，现有日志确认 ARM 宿主无法启动。没有可用的已授权 Windows 执行环境。未推送代码或触发远程测试。Windows 待执行上述两条 StorageCore 普通测试、ExperimentCore 和联合测试命令，历史通过记录未计入本次结果。
- 复核时 `xcrun simctl list runtimes` 仍为空，iOS 运行时正在下载。这里只确认 SDK 构建，不宣称模拟器启动、真机运行或设备测试通过。
