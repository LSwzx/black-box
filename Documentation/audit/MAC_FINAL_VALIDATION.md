# Black Box · Mac 后端完整回归验收

2027-01-01，主验收设备为 Apple M1 MacBook Pro。测试基线为本地 `main` 的 `53a6d5fae118293ccfe830805bc98f14f84d331a`。

**macOS 后端验收通过。** 六个工程各自运行 Debug 和 Release。两种配置的 98 项测试逐名相同，合计执行 196 次，无失败、无跳过。iOS 的 10 个 arm64 编译目标全部通过。模拟器和真机均未运行测试。

## 设备和工具链

| 项目 | 本机实测 |
| --- | --- |
| 硬件 | Apple M1，arm64，8 GB 统一内存。系统信息和 hw.memsize 均显示 8 GB，与任务清单的 16 GB 有差异 |
| 文件系统 | 内置 SSD，diskutil 显示物理容量 500.3 GB，数据卷为 APFS。开始时约 219 GiB 可用 |
| 系统 | macOS 27.3.1，构建号 26C91 |
| 开发工具 | Xcode 27.3（27C47），当前开发目录为 Xcode.app 内的 Contents/Developer |
| Swift | Apple Swift 6.4.4，Swift Package Manager 6.4.4 |
| SDK | iPhoneOS 27.3、iPhoneSimulator 27.3 |

## macOS 测试

每个工程和配置各用新的构建目录及临时目录，不过滤测试。通过 `swift test … list --skip-build` 获取发现清单，逐名与 Swift Testing 的 xUnit 报告比对，同时核查进程退出状态。参数化测试按测试声明计数，两个配置不合并为不同测试。线程检测和额外探针单独列出。

| 工程 | Debug 发现 | 通过 | 失败 | Release 发现 | 通过 | 失败 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| NeuralEngine | 39 | 39 | 0 | 39 | 39 | 0 |
| StorageCore | 6 | 6 | 0 | 6 | 6 | 0 |
| ExperimentCore | 35 | 35 | 0 | 35 | 35 | 0 |
| ResearchCore | 9 | 9 | 0 | 9 | 9 | 0 |
| BlackBoxApplication | 4 | 4 | 0 | 4 | 4 | 0 |
| Tests/Integration | 5 | 5 | 0 | 5 | 5 | 0 |
| **合计** | **98** | **98** | **0** | **98** | **98** | **0** |

所有清单与实际执行结果逐项一致。检查两种配置、线程检测和 iOS 编译输出，未发现 Swift 6 并发安全警告。未修改编译检查等级。

## StorageCore 专项

[FileStore.swift](../../Packages/StorageCore/Sources/StorageCore/FileStore.swift) 与受验提交一致。FileStore 的唯一实例状态为不可变的根目录 URL。每个同步事务在进程内静态锁保护下创建 FileManager，锁内没有挂起点，退出时释放锁。版本检查、写入、回读、目录移动及旧代清理都在同一事务中。枚举时目录名与单项代号分别受锁保护，不承诺全库同一时刻的快照。

- Thread Sanitizer 下 6 项测试全部通过。另将 [两项并发测试](../../Packages/StorageCore/Tests/StorageCoreTests/FileStoreTests.swift) 各重复 20 次，每次各 16 轮，累计 640 轮竞争。核实目标文件含线程检测插桩，测试二进制链接检测运行库。没有报告数据竞争，没有发现混代、状态错乱或备份丢失。
- 并发发布测试包含同一实验的四个读取任务、另一实验的读取和目录枚举，以及独立实例的保存。保存与删除使用相同预期代号竞争，每轮只有一方成功，另一方收到冲突。
- 结论限于本次实际执行的交错和单进程存储契约。跨进程测试验证先退出再恢复，未测试多个进程同时写入。

## APFS 独立临时目录验证

所有实验均使用临时目录，不读写正式实验库。额外探针以 Swift 6 完整并发检查编译受验 FileStore 源码，未写入项目。

| 场景 | 观测与结果 |
| --- | --- |
| JSON 和二进制文件 | 连续发布三代含中文的 JSON 与二进制属性列表，逐代重开、解码比对通过。最终只保留第 2、3 代 |
| 发布可见性 | 半成品暂存目录不会被加载。另用独立进程观察 4 MiB 快照发布，观察到暂存阶段，正式目录出现时三文件齐备，清单、记录代号与快照长度相符，最终快照逐字节一致 |
| 写入异常 | 拒绝空快照。另仅对临时写入子进程设置 64 KiB 文件大小上限，以 4 MiB 快照触发实际写入失败。第 3 代未发布，前两代全部六个文件逐字节不变，未遗留暂存目录 |
| 损坏与恢复 | 分别对 record.json 和 state.bin 等长翻转一位，均报告损坏，上一代内容保持一致。联合测试还覆盖截断快照后恢复并续训 |
| 重命名与删除 | ExperimentCore 的 lifecycle 验证改名、重新打开与删除副本后原实验仍在。探针确认按代号删除后活动目录无残留 |
| 异常中断 | Debug、Release 分别在空目录执行 InterruptionProbe。首进程在第 1 轮后按预期以 73 退出。两代清单、JSON 和二进制快照均可解析，快照长度与清单相符。新进程恢复至第 30 轮，与从头训练的完整快照相等，两次退出码均为 0 |

## iOS 编译与设备运行

使用不同的 DerivedData 目录重新执行 10 次 Debug 构建，核对退出码、构建成功标志，以及每个目标生成的 `arm64-apple-ios-simulator.swiftmodule` 或 `arm64-apple-ios.swiftmodule`。真机 SDK 构建关闭签名，未安装到实体设备。

| Package | iOS Simulator 27.3 arm64 | iOS 27.3 arm64 |
| --- | --- | --- |
| NeuralEngine | 编译通过 | 编译通过 |
| StorageCore | 编译通过 | 编译通过 |
| ExperimentCore | 编译通过 | 编译通过 |
| ResearchCore | 编译通过 | 编译通过 |
| BlackBoxApplication | 编译通过 | 编译通过 |

**设备运行未验收。** 截至本机 19:08，iOS 27.3（24C64）运行时仍在下载，约 5.3%。开始和结束时运行时及可用设备列表均为空，未启动 iPhone 或 iPad 模拟器，未进行真机运行测试。此项仍待验证。

## Git 状态与本地保留

- 开始时工作区、暂存区均干净，`git fsck --full` 通过。受验基线共 22 个提交。阶段 4.5 之后的 `1c18fb5`、`0b31cc2`、`b540313`、阶段 4.6 封板 `6468ec7` 与收尾修复 `872c48d` 均在同一祖先链上。其后为本次复核的 `53a6d5f`。
- 远端 [LSwzx/black-box](https://github.com/LSwzx/black-box) 的 main 实时查询为 `872c48d`。报告提交前本地领先 1、落后 0。本报告作为单独的本地文档提交后，相对该远端基线领先 2、落后 0，未更改受测源码、测试或清单。
- 核查跟踪文件名、常见凭据及私钥模式，未发现匹配项。旧环境报告含本机用户目录，已按负责人要求保留本地，未推送、未创建标签。本报告不复述该路径。

## 复测命令

从仓库根目录执行。将 p 替换为相应包名，mode 取 debug 或 release，联合测试把包目录改为 Tests/Integration。每个组合单独创建临时目录。

```sh
work=$(mktemp -d)
pkg="Packages/$p"
TMPDIR="$work/" swift test --package-path "$pkg" --scratch-path "$work/build" -c "$mode" -j 4 --disable-automatic-resolution --xunit-output "$work/tests.xml"
swift test --package-path "$pkg" --scratch-path "$work/build" -c "$mode" list --skip-build
swift test --package-path Packages/StorageCore --scratch-path "$work/tsan" --sanitize=thread
swift test --package-path Packages/StorageCore --scratch-path "$work/tsan" --sanitize=thread --filter concurrent --maximum-repetitions 20 --repeat-until fail
xcrun simctl list runtimes
xcrun simctl list devices available
(cd "Packages/$p" && xcodebuild -scheme "$p" -sdk iphonesimulator -destination 'generic/platform=iOS Simulator' -configuration Debug -derivedDataPath "$work/sim" -disableAutomaticPackageResolution -jobs 2 ARCHS=arm64 CODE_SIGNING_ALLOWED=NO build)
(cd "Packages/$p" && xcodebuild -scheme "$p" -sdk iphoneos -destination 'generic/platform=iOS' -configuration Debug -derivedDataPath "$work/device" -disableAutomaticPackageResolution -jobs 2 ARCHS=arm64 CODE_SIGNING_ALLOWED=NO build)
```

当上面的 pkg 为 Tests/Integration 且测试构建完成后，用同一个构建目录执行恢复探针。第一个进程的 73 为约定中断状态。

```sh
bin=$(swift build --package-path Tests/Integration --scratch-path "$work/build" -c "$mode" --show-bin-path)
root=$(mktemp -d)
rc=0
"$bin/InterruptionProbe" interrupt "$root" || rc=$?
test "$rc" -eq 73 && "$bin/InterruptionProbe" resume "$root"
```
