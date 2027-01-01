# Black Box 阶段 4.5 后端加固报告

2027-01-01 · Windows 11 x86_64 · Swift 6.4.4 · 基线 `eb004a2`

依据[全仓审计报告](audit/FULL_REPOSITORY_AUDIT.md)，2 项 H、6 项 M、3 项 L 均已有代码修复和正式回归测试。四个产品包与联合工程在 Debug、Release 下分别构建成功，各发现并通过 73 项测试，0 失败。原 59 项保留，新增 14 项。未进入 UI 阶段。

## 一、逐项验收

| 编号 | 原始表现 | 处理结果 | 通过的回归用例及关键断言 |
|---|---|---|---|
| H-01 | 损坏原件挡住整个列表，恢复后仍无法清理 | 列表逐项返回错误。根据 UUID 与代号定位，经显式确认后将整个坏目录移出活动库 | `damagedRevisionRequiresConsent` 检查拒绝未确认、过时代号、健康及活动项，隔离后验证旧代文件和恢复副本仍在。`uuidFileAndSingleDamagedGeneration` 检查无备份场景 |
| H-02 | 环境变化后模型版本 999 能被再次发布，挤掉好备份 | 完整加载先检查嵌套版本，再检查网络、形状、优化器、游标、数据与历史。写入前独立验证结构。同环境额外做精确恢复 | `unknownModelCannotDisplaceBackup` 对改名、导入、比较、取快照、删除、隔离及恢复未知代断言拒绝，核对原备份字节。`malformedForeignSnapshotsRejected` 注入六类结构或字段矛盾 |
| M-01 | UUID 普通文件导致清单整体失败 | 扫描按项区分目录类型和代号，普通文件独立返回错误 | `uuidFileAndSingleDamagedGeneration` 同时保留健康记录和错误项，异常普通文件未被移除 |
| M-02 | 冗余训练频数被改为 [1,71] 后出现不实的确定诊断 | 以数据集真实训练标签计数，逐轮验证矩阵行和并核对外层统计。无效或样本不足时不确认不平衡 | `countsMustMatchTrainingPartition` 检查真实 [34,38] 与伪造总数相同的统计，覆盖无历史记录。`insufficientCountsDoNotConfirmImbalance` 检查小样本、空历史、非法指标和全零计数 |
| M-03 | 异环境暂停记录无法区分续训与从头重开 | 详情标明精确续训、只能重开或不可用。重开生成来源可追溯的待启动新 ID | `foreignPauseRequiresNewIdentity` 拒绝跨环境续训，新实验从第 0 步启动，完成后原记录不变 |
| M-04 | MNIST 接受不生效的测试比例 | 新建配置拒绝显式测试比例，旧记录仅迁移默认 0.15。比较按实际分区 ID 判断 | `fixedTestSetHasNoFraction` 拒绝 0.10、0.15、0.50，验证旧默认值迁移与测试 ID 400～499。`offlineDigits` 保留 340 / 60 / 100 分区断言 |
| M-05 | 一次大降加微小噪声导致震荡误报 | 反转前后两个变化量均须达到 0.001 和峰值 5% 中的较大值 | `smallNoiseIsNotOscillation` 覆盖回归和分类。原 `oscillationAndGrowth` 继续验证强震荡与持续增长 |
| M-06 | 打开列表逐个构造 Trainer，阻塞控制 | 训练 actor 外读取清单、元数据与文件属性，锁按项释放。启动复用已验证的训练器 | `tenDigitSummariesAvoidRestoration` 断言列表零快照、零恢复，启动一次恢复，等长损坏由详情识别。`slowListDoesNotOwnTrainingActor` 人为阻塞列表，先完成暂停、恢复、取消才放行清单 |
| L-01 | 只改学习率也报告优化器改变 | 分别比较算法类型、Adam 其他参数和学习率 | `optimizerAndRateAreIndependent` 运行四次二维点实验，分别验证三种差异只出现对应标签 |
| L-02 | 多分类夹具中间输入列梯度恒为零 | 保留原矩阵，新增 784 列非零输入、十类标签、无正则项的独立 Double 检验 | `denseTenClassGradient` 检查首、中、尾等五列的 20 个非零梯度，绝对误差均小于 1e-6 |
| L-03 | 重开只见失败状态，没有原因 | 可选失败对象仅持久化错误码、枚举操作、Epoch 和批次偏移 | `failureDetailsSurviveReopeningAndLegacyDecoding` 触发数值错误后重载，检查字段白名单、路径过滤和旧记录兼容 |

回归入口位于 [HardeningTests](../Packages/ExperimentCore/Tests/ExperimentCoreTests/HardeningTests.swift)、[SemanticsTests](../Packages/ExperimentCore/Tests/ExperimentCoreTests/SemanticsTests.swift)、[ListTests](../Packages/ExperimentCore/Tests/ExperimentCoreTests/ListTests.swift)、[PersistenceTests](../Packages/ExperimentCore/Tests/ExperimentCoreTests/PersistenceTests.swift)、[GradientTests](../Packages/NeuralEngine/Tests/NeuralEngineTests/GradientTests.swift) 及 [ResearchTests](../Packages/ResearchCore/Tests/ResearchCoreTests/ResearchTests.swift)。

## 二、列表与暂停测量

在仓库外分别复制审计基线与本轮源码。两边使用同一份临时计时用例，在 `FileStore` 实际读取二进制内容和 `Trainer.init(config:dataset:)` 入口加入计数输出，按每次列表起止标记统计。临时副本最初用 `swift build --build-tests` 编译时遇到模块未启用测试导入的问题，改用与基线一致的 `swift test -c release --filter auditBenchmark` 构建。两边构建完成后依次加 `--skip-build` 独立复测，均实际发现并通过 1 项探针。计数打印未进入产品代码。

每次在新的本地目录创建 10 个未训练的 `.demo(.mnist)` 实验。使用 `ContinuousClock` 计时三次列表。再增加一个二维点控制实验，批量 1、上限 500 轮、种子 42，确保采样时仍在训练。每次启动或继续后发起并发列表，等待 5 毫秒再计时 `pause` 至检查点保存返回。控制实验不计入前面的十条列表基准。

| 指标 | 基线三次 | 修复后三次 | 中位数变化 |
|---|---|---|---|
| 10 条列表耗时，毫秒 | 766.17 / 771.97 / 952.70 | 35.30 / 44.97 / 33.31 | 771.97 → 35.30，减少约 95.4% |
| 每次列表读取快照次数 | 10 / 10 / 10 | 0 / 0 / 0 | 10 → 0 |
| 每次列表构造训练器次数 | 10 / 10 / 10 | 0 / 0 / 0 | 10 → 0 |
| 并发列表时暂停响应，毫秒 | 784.90 / 773.04 / 797.97 | 41.25 / 57.44 / 46.12 | 784.90 → 46.12，减少约 94.1% |

原审计记录的独立列表中位数约 3.06 秒。本轮按相同样本量重新测了基线，采用同次对照，未将不同时间的数字混合计算。计时受文件缓存、系统负载和设备影响。正式回归断言实际调用次数和控制操作顺序，避免用单台机器的绝对耗时作为通用门槛。

## 三、构建与恢复证据

在仓库根目录对 `Packages/NeuralEngine`、`Packages/StorageCore`、`Packages/ExperimentCore`、`Packages/ResearchCore`、`Tests/Integration` 逐一执行以下命令，分别替换 `$path` 与 `$mode`（debug、release）。

```powershell
swift build -c $mode --package-path $path --disable-automatic-resolution
swift test -c $mode --package-path $path --disable-automatic-resolution
```

| 工程 | 新增 | Debug 通过 / 失败 | Release 通过 / 失败 |
|---|---:|---:|---:|
| NeuralEngine | 1 | 35 / 0 | 35 / 0 |
| StorageCore | 0 | 4 / 0 | 4 / 0 |
| ExperimentCore | 11 | 21 / 0 | 21 / 0 |
| ResearchCore | 2 | 9 / 0 | 9 / 0 |
| Integration | 0 | 4 / 0 | 4 / 0 |
| 总计 | 14 | 73 / 0 | 73 / 0 |

两个构建模式为同一套测试。Swift Testing 汇总均非零。Release 验证结果为二维点准确率 100%、正弦 MSE 0.00647158、MNIST 子集准确率 85%。联合测试在诊断前后比对存储字节与原实验值，从头复现后核对快照。另用两个独立进程完成 `interrupt`（退出 73）与 `resume`（退出 0），从第 1 轮恢复到第 30 轮，最终快照与从头训练完全相等。限制网络代理后重跑四项联合测试通过。详见[联合测试报告](INTEGRATION_TEST_REPORT.md)。

## 四、使用边界

- 列表只能说明摘要可读。缺失和已知长度不符会直接标记。等长位翻转与嵌套未知版本需要完整校验，详情发现后按代号标记。隔离是保留原目录的可追溯操作，不自动回收磁盘空间。
- 异环境通过改写测试记录中的系统标记模拟，未实测跨设备迁移。完整验证依赖本机存在身份匹配的数据集。同一根目录仍按单进程、单管理器写入设计，进程退出实验未覆盖物理断电。
- 研究规则的幅度门槛是启发式选择，建议仍需用户判断。代理限制不等于物理断网。未测试 Apple 设备和最终应用体验。
