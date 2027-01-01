# Black Box · Windows 开发收尾审查

2027-01-01，Windows 11 x86_64，Swift 6.4.4。审查基线为本地 `main` 的 `6468ec79b1fe2404986f472f723a41693482292f`。报告中的源码行号对应这一提交。本次只做审查和验证，未修改产品、测试目标或依赖。

**后续状态**　下文保留审查基线的原始复现。本地修复结果见末尾第五节，不代表改动已进入远端仓库。

## 结论与交接

**建议结束 Windows 开发，保留以下待处理事项。** 现有常规工作流可以演示。跨环境记录重写仍可能淘汰好备份，接入真实存量数据前应优先处理 H-01。Apple 平台编译尚未核验，首次构建需单独检查最低系统版本。此次未看到真实用户数据损失。

实查 GitHub `main` 指向 `84a295c`，本地多出 `1c18fb5`、`0b31cc2`、`b540313`、`6468ec7` 共四次提交。**直接从当前 GitHub 主分支检出会缺少阶段 4.6 的应用接口和演示。** 本次未推送。交接以提交 ID 为准，勿依赖 Windows 的 `.build` 目录。

| 优先级 | 编号与问题 | 证据 |
|---|---|---|
| H | H-01 异环境记录重写可淘汰可恢复的正常备份 | 人工构造洗牌顺序矛盾，复现 |
| M | M-01 保存失败后的事件、订阅与续训状态不一致 | 临时制造存储代号冲突，复现 |
| M | M-02 决策图在训练前即包含保留测试标签 | 两个内置数据集实测 |
| M | M-03 Apple 最低系统版本未声明 | 静态兼容性风险，未在 Mac 验证 |
| M | M-04 异环境就绪草稿不能直接启动或重开 | 临时变更运行环境标记，复现 |
| L | L-01 旧测试规划仍把仓库描述为空测试目标 | 文档核对 |

H 表示优先保护存量数据，M 影响实验可信度、状态操作或平台接入，L 影响文档理解。优先级按潜在后果划分，和触发频率分开说明。

## 一、逐项发现

### H-01　异环境记录能再次发布不一致的洗牌顺序

[结构检查](../../Packages/NeuralEngine/Sources/NeuralEngine/Snapshot.swift#L33-L51)对排列排序后与训练分区比较，能保护成员集合。真正的[洗牌复演](../../Packages/NeuralEngine/Sources/NeuralEngine/Snapshot.swift#L160-L169)只在重建训练器时执行。[仓储加载](../../Packages/ExperimentCore/Sources/ExperimentCore/Repository.swift#L129-L150)在环境不相等时提前返回。[改名](../../Packages/ExperimentCore/Sources/ExperimentCore/ExperimentManager.swift#L192-L197)会重新发布快照，[存储](../../Packages/StorageCore/Sources/StorageCore/FileStore.swift#L171-L180)仅保留两代。

**复现结果。** 用临时库导入完成示例，仅交换 `permutation` 的前两个 ID，使用 `FileStore.save` 正常编码并重新生成清单。同环境详情报 `invalidSnapshot("shuffle")`。随后写回好版本作为第 3 代，在第 4 代使用同一异常排列，只更改系统标记。确认第 3 代快照仍与原始字节相同。此时详情返回 `completed`，改名成功生成第 5 代，现存两代均带错误排列。

这是具备合法文件校验值的逻辑矛盾，正常切换系统不会自行修改排列。之前修复的未知模型版本检查仍有效。此次发现涉及同一格式内的排列与随机流一致性，实际验证的是备份轮换风险，未证明已训练权重错误。

**建议及验收。** 将不依赖浮点数学库的整数洗牌复演和随机状态核对放到所有环境的共用校验中。对不能完整验证的外来记录，保留只读显示，禁止覆盖最后一代有效备份。增加同环境与异环境排列交换、随机状态错位和改名回归，断言拒绝写入、代号不变、好备份仍可取回。

### M-01　轮末保存失败时，上层看到的状态与实际可执行操作矛盾

[训练器](../../Packages/NeuralEngine/Sources/NeuralEngine/Trainer.swift#L183-L199)完成一轮后可能已经把游标移到下一轮。[管理器](../../Packages/ExperimentCore/Sources/ExperimentCore/ExperimentManager.swift#L267-L301)在随后保存失败时使用该游标发送失败事件。存储失败留在内存，磁盘保留上次成功状态。[详情](../../Packages/ExperimentCore/Sources/ExperimentCore/ExperimentManager.swift#L53-L72)和[订阅及启动](../../Packages/ExperimentCore/Sources/ExperimentCore/ExperimentManager.swift#L209-L245)使用了不同判断依据。

**复现结果。** 在临时 Points 实验启动成功后创建空的下一代目录，使首次轮末保存遭遇 `conflict`。`wait` 正确抛错，但消息为 `trainingFailed`、第 2 轮、第 0 批，实际失败操作是保存第 1 轮。撤除临时冲突后，详情为 `failed`、`continuation == .unavailable`，没有持久化的引擎失败对象。重新订阅抛 `invalidTransition`，同一管理器直接 `resume` 却成功。已有良好检查点未被覆盖。

**建议及验收。** 区分计算错误和保存错误，事件同时提供失败操作对应的轮次与最后可恢复位置。将详情、订阅和续训统一到同一状态判断。临时故障消失后应允许先订阅、再从最近持久化位置恢复，或统一拒绝并给出明确原因。回归还应检查没有重复轮次和静默丢失结束事件。

### M-02　二维图表向调参者暴露了测试标签

[模型视图](../../Packages/ExperimentCore/Sources/ExperimentCore/ModelInspection.swift)传入完整数据，[网格实现](../../Packages/NeuralEngine/Sources/NeuralEngine/Visualization.swift#L110-L123)返回所有原始样本及真实标签，未携带分区角色。

在 ready 状态用默认配置生成 4×4 网格，以快照 `partitions.test` 核对样本 ID。Points 返回 80 个点，测试集 12 个标签全部可见。Noisy Points 返回 100 个点，测试集 14 个标签全部可见。**未发现测试样本参与参数更新。** 风险是使用者能对照答案选结构、调参数，削弱独立测试的意义。仅凭当前图表返回值，界面无法区分这三种分区。

建议默认绘图仅附训练样本，需要时单独开启验证集。独立测试标签留到最终评估，或者提供明确的分区标记和受控展示入口。测试应检查训练期返回 ID 与测试集交集为空，同时保证相同网格点的模型预测不变。

### M-03　Apple 平台最低部署版本有待确认

五包和联合工程的清单均未指定顶层部署版本，`.when(platforms: [.windows])` 只是 Windows 测试编译选项。[训练管理器](../../Packages/ExperimentCore/Sources/ExperimentCore/ExperimentManager.swift#L254-L262)和[事件节流](../../Packages/ExperimentCore/Sources/ExperimentCore/ExperimentEvent.swift#L48-L64)无条件使用 `ContinuousClock`。[Apple 的可用性说明](https://developer.apple.com/tutorials/data/documentation/swift/continuousclock.md)列出 macOS 13、iOS / iPadOS 16 起可用。[SwiftPM 平台规则](https://docs.swift.org/package-manager/PackageDescription/PackageDescription.html#supportedplatform)说明省略平台配置时会采用默认目标，依赖与上层包的版本要求也需相容。

如果实际默认部署目标低于所用 API 的要求，编译可能遇到可用性诊断。这是源码风险，未将它判定为已发生的 Mac 构建失败。首次 Apple 构建应核对每个包、联合工程及未来 App 的有效部署目标，按目标设备统一最低版本，再验证 Debug、Release、资源导入和事件流。

### M-04　异环境下的 ready 草稿缺少直接的操作入口

仅修改未训练草稿的系统标记后，`detail` 仍显示 `ready`。[启动](../../Packages/ExperimentCore/Sources/ExperimentCore/ExperimentManager.swift#L231-L241)报 `incompatibleEnvironment`，[按原配置重新开始](../../Packages/ExperimentCore/Sources/ExperimentCore/ExperimentManager.swift#L346-L355)报 `invalidTransition`，原因是[可继续方式](../../Packages/ExperimentCore/Sources/ExperimentCore/Record.swift#L139-L145)只涵盖暂停和中断状态。实测使用相同配置执行 `update` 后能启动。该操作会重建初值并写入新一代，并非原地精确续训。

建议在草稿能力中显式标明是否需要按本机环境重建。经用户确认后按原配置另建或更新，保留来源，避免界面展示一个必然失败的启动按钮。测试应覆盖切换构建模式与系统版本，确保没有隐式改写原件。

### L-01　旧版文档仍声称没有测试

[TESTING.md 第 3 行](../TESTING.md#L3)保留初始化阶段的空目标描述。虽已标为历史规划，单独阅读容易误解。建议加醒目的归档指引，以[当前测试策略](../TESTING_STRATEGY.md)和[阶段 4.6 报告](../BACKEND_FINALIZATION_REPORT.md)为准。


## 二、范围与已具备的能力

清点当前提交的 114 个跟踪文件，其中 Swift 文件 64 个，含 6 份包清单、28 份源文件及工具、30 份测试文件。审查覆盖依赖方向、计算、状态流转、存储、演示资源、接口、文档和测试。按风险复核关键路径，未做逐行形式化证明。

| 组件 | 已实现并纳入复查的功能 |
|---|---|
| NeuralEngine | Float 张量、MLP、稳定分类损失和回归损失、手动反传、权重 L2、SGD 与 Adam、分区和种子、训练快照、按需激活和权重统计、批量二维推理 |
| StorageCore | 本地分代发布、校验、冲突检测、逐条扫描、当前和上代读取、带代号的清理。限单进程写入场景 |
| ExperimentCore | 预设与自建实验、控制训练、异步事件、历史指标、恢复和复现、比较、模型检查。历史指标可查不代表每轮权重都存在 |
| ResearchCore | 只读分析过拟合、剧烈震荡或增长、停滞、类别不均衡及分类混淆。返回证据、置信程度及建议 |
| BlackBoxApplication | 统一调用实验、训练和分析接口。确认建议后派生实验，启动仍需单独调用 |
| 联合工程 | 预设导入、持久化重开、故障恢复、只读诊断、演示和独立进程中断探针 |

## 三、本次实测记录

各工程分别运行 `swift test -j 4 -c <模式> --package-path <路径> --disable-automatic-resolution`，模式为 `debug` 和 `release`。逐项比对 Swift Testing 的通过名称，两种模式各有 89 个不同名称，集合完全一致。12 次运行均返回 0。

| 工程 | Debug 通过 / 秒 | Release 通过 / 秒 |
|---|---:|---:|
| Packages/NeuralEngine | 38 / 29.417 | 38 / 0.823 |
| Packages/StorageCore | 4 / 0.190 | 4 / 0.156 |
| Packages/ExperimentCore | 29 / 28.169 | 29 / 22.197 |
| Packages/ResearchCore | 9 / 0.004 | 9 / 0.003 |
| Packages/BlackBoxApplication | 4 / 2.071 | 4 / 1.256 |
| Tests/Integration | 5 / 46.519 | 5 / 20.167 |
| **合计** | **89 通过，0 失败** | **89 通过，0 失败** |

表内耗时来自测试框架，不含编译。以下额外验证不重复计入总数。故障复现使用仓库外的临时 Swift 工程和独立实验目录，未修改正式测试，未操作用户实验库。

- **数值核对。** Release 的 20 组梯度输出中，与 Double 参考比较的最大误差约为 `4.635 × 10⁻⁸`。固定小样本实验中，Points 准确率为 1.0，Sine 最终 MSE 为 0.00647158，MNIST 子集验证准确率为 0.85。这些结果仅适用于对应测试配置。
- **干净源码。** 用当前提交的 `git archive` 在仓库外解包，从无构建产物的目录重新构建 Release 联合工程，构建用时 112.93 秒，5 项全过。两份 MNIST 样本的 SHA-256 相同且符合仓库说明，均为 `6B42035A1B7DC588F1C23AE6C0E40AC11234D8403D8667F506D921676B974917`。
- **中断恢复。** Release 探针在第 1 轮后按预期退出 73，第二进程恢复到第 30 轮，完整快照与连续运行相等，退出 0。这验证同环境检查点恢复，未模拟物理断电。
- **演示。** 单独运行 Release 演示用时 2.667 秒。实际读取预设、曲线、网格、激活、权重和诊断，派生新实验、训练再比较。验证数据损失差为 −0.17906463（新减旧）。同时改变了轮数与 L2，不能单独归因于 L2。未计入界面操作和阅读时间。
- **离线边界。** 包均用本地路径依赖，核心未引入网络 API、SwiftUI、CoreML 或 Accelerate。测试进程设置不可达代理，限制 Git 仅允许本地文件协议。没有禁用物理网卡。远端版本核对与源码资料查询独立于测试。

### 列表延迟的补充观察

10 条 MNIST 记录在其他构建结束后，单独运行 Release 用例 `tenDigitSummariesAvoidRestoration` 测得列表 **75.52 ms**。在全套并行用例中 Release 为 5.338 秒、Debug 为 6.631 秒。与其他作业重叠的三次单项运行分别记录 1.277、25.636、3.690 秒。所有这些读取均为 **0 次快照读取、0 次训练器恢复**。

[摘要读取](../../Packages/ExperimentCore/Sources/ExperimentCore/Repository.swift#L21-L42)仍涉及逐条文件操作，[文件锁](../../Packages/StorageCore/Sources/StorageCore/FileStore.swift#L31)在进程内共享。当前没有把等待锁、磁盘和 CPU 调度分开计时，不能把波动归因于某一项，也不能据此断言相对阶段 4.5 已回退。建议在目标设备分别测空闲和训练并发下的多次列表耗时及暂停延迟，避免用单次空闲成绩承诺交互上限。

## 四、收尾边界

本报告由 Codex 辅助审查、编写并运行临时故障探针后生成。以上问题均保留待处理，未代替项目负责人作人工验收。本次没有提交、推送、打标签、创建 App 或启动 UI 开发。Windows 审查到此结束。

## 五、本地修复复验

本节对应负责人指定的 H-01 与 M-01～M-04。保留原审查基线，L-01 未纳入本次修改。

| 编号 | 修复后的契约 | 回归依据 |
|---|---|---|
| H-01 | 所有环境复核分区、初始化随机数消耗、逐轮排列与随机状态。异环境重写已有实验还需验证本机能否重建快照。校验失败不发布、不轮换。 | `shuffleReplayProtectsBothGenerations` 对同环境和异环境分别交换顺序、篡改洗牌和初始化流，核验代号、备份字节和恢复副本。`unverifiableForeignPreprocessingCannotRotateBackup` 检查预处理不符时的写保护。 |
| M-01 | `trainingFailed` 区分已落盘的计算失败与写盘中断。后者记录失败操作及上次提交游标，`wait` 传播错误。故障解除后以已验证的磁盘记录为准，可重新订阅并继续。 | `checkpointConflictReportsActualEpochAndAllowsRetry` 在第 1 轮和最后一轮制造真实目录冲突。核验无虚假完成、轮次不重复、恢复后的快照与独立训练一致。 |
| M-02 | 决策图、网格坐标范围及按 ID 查询的激活值都限定在当前模型的训练分区，历史模型沿用其快照分区。 | `inspectionNeverIncludesHeldOutSamples`、`unselectedOutliersDoNotChangeGrid`、`activationPickerHidesReservedDigitsAndRegressionHoldouts`，另加强预设与应用端联合断言。 |
| M-03 | 所有包和联合工程显式声明 macOS 13、iOS / iPadOS 16。 | [部署目标检查](../../Tests/CheckPlatforms.ps1) 用 SwiftPM 逐份解析，6/6 一致。尚未在 Apple SDK 上实编。 |
| M-04 | 异环境草稿返回 `canStart == false` 和 `restartOnly`。使用已有重开接口新建 ID，保留原配置和来源，不自动启动。 | `foreignDraftRestartsExplicitlyWithoutChangingSource` 模拟系统或构建配置差异，核对新实验从零步启动且原记录完整不变。 |

### M-02 样本隔离

应用层接口签名不变。底层模型没有分区信息，生成网格时必须显式传入选择的样本 ID。只在选中行上取坐标、标签和范围。训练、暂停、完成和历史检查点均遵守同一规则。验证指标继续可查，完成训练不会自动显示测试标签。

- 选择器只返回训练 ID。混合合法和隐藏 ID 的请求整批拒绝。非默认划分下逐项核对两个分类任务的实际分区、坐标与标签，并在同一坐标对照真实前向输出。
- 将未选样本从一侧极值移至另一侧并翻转标签，两个 17×17 网格连同范围、样本和概率均完全相等。
- 仓库外仅导入 `BlackBoxApplication` 的客户端可编译 `Preset.points`，继续调用 `load()` 则编译器明确报内部访问限制。此检查针对公开接口，未对随包原始资源实施加密或访问控制。

在仓库外再次运行原审查场景，使用默认划分、未启动的草稿及 4×4 网格。两项返回的 ID 序列都与快照训练分区逐项相等。

| 数据 | 修复前返回点数 | 修复后返回点数 | 修复前可见测试标签 | 修复后可见测试标签 |
|---|---:|---:|---:|---:|
| Points | 80 | 56 | 12/12 | 0/12 |
| Noisy Points | 100 | 72 | 14/14 | 0/14 |

同一外部探针中，第 1 轮写盘冲突准确报第 1 轮第 7 批，解除冲突后可重新订阅并续训。第 4 代错误洗牌顺序在模拟异环境中读取、改名均被拒绝，第 3 代正常快照保持原字节。异环境草稿按配置另建后可启动。

### 本地修复后的完整结果

Windows 11，Swift 6.4.4，沿用第三节命令，重新核对 Swift Testing 实际发现的测试名。两种构建模式中原 89 项均保留，新增 7 项，无重名，集合一致。

| 工程 | Debug 通过 | Release 通过 |
|---|---:|---:|
| NeuralEngine | 39 | 39 |
| StorageCore | 4 | 4 |
| ExperimentCore | 35 | 35 |
| ResearchCore | 9 | 9 |
| BlackBoxApplication | 4 | 4 |
| Tests/Integration | 5 | 5 |
| **合计** | **96 项，0 失败** | **96 项，0 失败** |

两种模式另行运行跨进程中断探针，均在第 1 轮后退出 73，第二进程恢复至第 30 轮并与连续运行的完整快照相等，退出 0。部署清单、调用权限和仓库外复现实验均单独计，不增加正式测试数量。此处未作 Mac、iPhone 或 iPad 验收。
