# Black Box 全仓审计报告

审计日期为 2026-12-31。基线为 `main` 分支的 `eb004a2d9450f029581f7639be67196ee3c15c93`，审计开始时工作区干净。范围覆盖当时的 90 个跟踪文件，包括四个 Swift 包、集成工程、资源、工程配置、设计文档和应用占位目录。

## 一、审计结论

**建议先完成后端修复与回归，再开始 UI。** Windows 上已能完成创建、训练、保存、重载、复现、对比和本地诊断。Debug 和 Release 各通过 59 项测试。额外检查发现 **2 项 H、6 项 M、3 项 L**，均未在本次审计中修复。最需要先处理的是损坏实验无法通过管理器清理，以及跨环境读取时无效快照可能再次写入并挤掉有效备份。

优先级按后果和可恢复性划分。H 涉及实验库可用性或最后一份有效备份，应最先修复。M 影响诊断可信度、配置语义、恢复操作或交互速度，应在后端验收时处理。L 属于解释、测试覆盖或排障能力缺口。H-02 和 M-02 用刻意构造的记录验证数据边界，未发现现有用户数据已损坏。

| 编号 | 问题 | 证据 | 主要模块 |
|---|---|---|---|
| H-01 | 恢复成功后，损坏原件仍无法删除，普通列表持续失败 | 文件截断实测 | ExperimentCore / StorageCore |
| H-02 | 跨环境读取接受未知模型版本，重命名可挤掉有效备份 | 构造记录实测 | ExperimentCore / NeuralEngine |
| M-01 | 根目录中一个 UUID 同名普通文件使容错清单也失败 | 文件系统实测 | StorageCore |
| M-02 | 错误的训练类别频数可被当成已观察到的不平衡 | 构造记录实测 | ExperimentCore / ResearchCore |
| M-03 | 暂停记录跨环境后缺少可执行操作提示与重新运行入口 | 模拟环境变化 | ExperimentCore |
| M-04 | MNIST 接受不生效的测试集比例，比较可能报告虚假差异 | 分区实测、比较逻辑审查 | NeuralEngine / ExperimentCore |
| M-05 | 快速下降后的小幅噪声触发剧烈震荡建议 | 规则边界实测 | ResearchCore |
| M-06 | 列表逐条重建训练器，10 条 MNIST 记录耗时约 3 秒 | Release 实测 | ExperimentCore |
| L-01 | 只改学习率会同时标记优化器改变 | 两次训练实测 | ExperimentCore |
| L-02 | 多分类梯度用例的大多数首层数据梯度恒为零 | 测试夹具审查 | NeuralEngineTests |
| L-03 | 训练失败原因仅保留在进程内 | 错误路径审查 | ExperimentCore |

## 二、已实现的功能及边界

| 组成 | 已实现 | 当前边界 |
|---|---|---|
| [NeuralEngine](../../Packages/NeuralEngine/Sources/NeuralEngine) | 连续 Float 向量和行主序矩阵、1～3 个隐藏层的 MLP、ReLU / Sigmoid / Tanh / Linear、手动反向传播、SGD 和 Adam | 小型全连接网络。分类直接用 logits 计算二分类或多分类交叉熵，正弦回归用 MSE |
| [训练与恢复](../../Packages/NeuralEngine/Sources/NeuralEngine/Trainer.swift) | 固定随机流、划分与打乱、训练集拟合预处理、批次推进、训练和验证指标、独立测试入口、暂停和取消、模型及完整训练快照 | 分类记录准确率和混淆矩阵，回归记录 MAE。只保存模型无法续训 |
| [StorageCore](../../Packages/StorageCore/Sources/StorageCore/FileStore.swift) | 本地 JSON 元数据、二进制属性列表快照、清单和校验值、临时目录回读后发布、代号冲突检查、保留最近两代 | 单进程锁。校验用于发现意外截断和位翻转，多进程并发写入与断电耐久性未验证 |
| [ExperimentCore](../../Packages/ExperimentCore/Sources/ExperimentCore/ExperimentManager.swift) | 创建、列表、详情、改名、删除、异步运行控制、轮末保存、恢复上一代为新实验、完成后复现及双实验比较 | 一个管理器同时推进一个实验。异常退出后退回最近已发布的检查点。耗时统计覆盖训练器推进，不含完整保存和等待时间 |
| [数据与预设](../../Packages/ExperimentCore/Sources/ExperimentCore/Catalog.swift) | 二维点、带噪声二维点、正弦、500 条 MNIST 子集和可导入的已完成实验 | MNIST 有 100 条独立保留测试样本。演示记录来自真实历史，支持查看后手动调整再运行 |
| [ExperimentRecords](../../Packages/ExperimentCore/Sources/ExperimentRecords/ExperimentSummary.swift) 与 [ResearchCore](../../Packages/ResearchCore/Sources/ResearchCore/Researcher.swift) | 只读摘要支持过拟合、损失异常、停滞、类别不平衡和分类混淆五类规则，返回证据、置信程度和建议键 | 不持有管理器或写入接口。建议需要用户确认，英文展示文案留给后续应用 |
| [集成工程](../../Tests/Integration) 与项目文档 | 端到端工作流、独立进程中断探针、设计、测试记录、资源说明、AI 使用记录 | App 和 Features 尚为占位。当前交付范围到后端，未验证界面、Apple 打包或三分钟整体体验 |

**数学核对。** [反向传播](../../Packages/NeuralEngine/Sources/NeuralEngine/Backward.swift)使用损失对输出的导数，沿层倒序传播。损失已按批次归约，权重取输入转置乘局部梯度，偏置沿批次求和。L2 损失取 `λ/2 · ΣW²`，只给权重梯度加 `λW`，Adam 对含正则项的梯度累积一、二阶矩。结合下方数值检验，本轮未发现重复平均、偏置受罚或分类输出重复激活的问题。未观察到验证集或测试集参与参数更新。

**离线核对。** 四个包及联合工程使用本地依赖，未见必须联网的服务、登录、运行时下载或 Apple 专属计算依赖。训练样本与测试夹具的两份 `mnist.bin` 各 392,500 字节，SHA-256 均为 `6B42035A1B7DC588F1C23AE6C0E40AC11234D8403D8667F506D921676B974917`，与[资源说明](../../Packages/ExperimentCore/MNIST.md)一致。本轮禁用 SwiftPM 自动依赖解析，未物理断网，也未核验最终 App 的资源包和英文署名。

## 三、高优先级问题

### H-01　损坏原件无法清理，恢复后普通列表仍不可用

**复现。** 在临时库创建实验，改名生成第二代，把最新 `state.bin` 改成单字节 `0x00`。`recoverPrevious` 成功生成独立实验，读取新实验正常。随后 `delete(原 ID)` 与 `list()` 均报 `corrupt`。`inventory()` 仍能按条返回结果，所以其他实验仍可找回。若只有一代，连上一代恢复路径也不可用。

**原因与影响。** [ExperimentManager.swift 第 59～91 行](../../Packages/ExperimentCore/Sources/ExperimentCore/ExperimentManager.swift#L59-L91)的普通列表对任一详情错误都会抛出异常，删除仅为取得代号就要完整读取损坏内容。[恢复逻辑](../../Packages/ExperimentCore/Sources/ExperimentCore/ExperimentManager.swift#L221-L232)保留原件是合理的，但缺少后续清理入口。[存储删除](../../Packages/StorageCore/Sources/StorageCore/FileStore.swift#L130-L137)本身只需要匹配最新代号。

**修复与验收。** 用逐项容错清单作为默认浏览入口。允许在不解码快照的情况下读取代号，经明确确认后隔离损坏目录，继续校验预期代号并拒绝操作活动实验。覆盖单代损坏、两代恢复、并发改代、未知格式保护。清理后健康实验与恢复副本应可列出，过时代号不能删除新数据。

### H-02　异环境记录跳过结构校验，再次写入可能淘汰有效备份

**复现。** 用 `FileStore.save` 写入合法编码且清单校验值匹配的测试记录。保留外层版本 1，把 `snapshot.model.version` 设为 999。同环境读取报 `invalidSnapshot("modelVersion")`。只改变元数据中的系统标记后，`detail` 返回 `completed`，`savedSnapshot` 返回版本 999。另一组实验从有效第 3 代写入异常第 4 代，调用 `rename` 后发布第 5 代，当前代和上一代均为 999。另将带噪声示例的配置改成 `points`，异环境详情同时返回配置 `points` 和实际数据标识 `noisyPoints`。

**原因与影响。** [Repository.swift 第 43～80 行](../../Packages/ExperimentCore/Sources/ExperimentCore/Repository.swift#L43-L80)始终验证外层字段，但只有环境完全相同时才重建训练器并执行[内部校验](../../Packages/NeuralEngine/Sources/NeuralEngine/Snapshot.swift#L85-L143)。编码再解码只能证明可往返。[改名](../../Packages/ExperimentCore/Sources/ExperimentCore/ExperimentManager.swift#L79-L84)会再次保存整份快照，[保留两代的策略](../../Packages/StorageCore/Sources/StorageCore/FileStore.swift#L119-L126)会移除更早的好版本。切换构建模式就可能进入异环境分支。触发备份损失还需要异常内容和再次写入，正常的环境切换本身不会制造版本 999。模型预测仍有独立版本检查。

**修复与验收。** 抽出不依赖平台的结构校验，读取和发布时均检查嵌套版本、网络及参数形状、优化器状态、游标与历史、数据集身份。将依赖本机重算的复现检查单独用于严格续训。遇到未知版本只显示受限摘要，禁止重新发布。分别用相同和不同环境跑同一组异常记录，断言改名、导入和比较均不会把无效记录当成健康实验，失败后有效代仍能读回。

## 四、中优先级问题

### M-01　UUID 文件导致容错清单整体失败

在实验根目录放一个名称为合法 UUID 的普通文件。原本能返回 3 条结果的 `inventory()` 直接抛出 `io`，底层为 Windows 错误 267。[FileStore.list](../../Packages/StorageCore/Sources/StorageCore/FileStore.swift#L89-L96)只验证名称，随后[枚举版本](../../Packages/StorageCore/Sources/StorageCore/FileStore.swift#L45-L51)把它当作目录，异常发生在管理器逐条处理之前。这与 H-01 的快照损坏处于不同层。

建议先确认目录类型，再按条目报告异常，根目录整体不可读时继续返回明确错误。回归需同时放入健康目录、同名规则的普通文件和损坏目录，确保健康实验可见且异常文件未被自动删除。

### M-02　外层类别频数与训练历史不一致仍能产生确定诊断

已完成示例的训练混淆矩阵为 `[[33,1],[11,27]]`，真实行和是 `[34,38]`。仅将 `record.classCounts` 改为总数相同的 `[1,71]` 并由存储层重新生成清单。同环境下详情读取成功，[摘要](../../Packages/ExperimentCore/Sources/ExperimentCore/Record.swift#L88-L100)把错误值交给[不平衡规则](../../Packages/ResearchCore/Sources/ResearchCore/Researcher.swift#L97-L107)，产生 `imbalance / observed`。

[创建时](../../Packages/ExperimentCore/Sources/ExperimentCore/Repository.swift#L25-L29)会正确统计训练标签，但读取时没有把冗余字段与历史交叉核对。建议有历史时从已验证的**训练集**矩阵行和派生频数，无历史时按训练分区核对，无法确认时返回证据不足。测试使用总数不变的错配、缺类和正常记录，确保真实不平衡仍能识别，验证集频数不可代替训练集频数。

### M-03　跨环境暂停记录缺少可继续操作的明确说明

实际暂停实验后只改变保存的系统标记。详情仍为 `paused`，`resume` 返回 `incompatibleEnvironment`，`reproduce` 返回 `incomplete`。[环境定义](../../Packages/ExperimentCore/Sources/ExperimentCore/Record.swift#L9-L38)包括操作系统版本、CPU、构建模式、引擎和编译器系列。[启动](../../Packages/ExperimentCore/Sources/ExperimentCore/ExperimentManager.swift#L101-L110)和[恢复上一代](../../Packages/ExperimentCore/Sources/ExperimentCore/ExperimentManager.swift#L221-L225)要求环境一致，[复现](../../Packages/ExperimentCore/Sources/ExperimentCore/ExperimentManager.swift#L198-L210)只接受已完成实验。

严格续训限制有利于保护实验可信度，应保留。当前可手动取配置调用 `create` 重新开始，但后端没有统一表达可用操作。建议在详情提供可续训、只读、可按原配置新建等能力标记，对有效的异环境记录支持用户确认后从第 0 步新建并保留来源。测试应验证原实验不被覆盖，重新开始不能被标记为精确续训。

### M-04　MNIST 的测试集比例可配置但不生效

用种子 42、验证比例 0.15，分别把测试比例设为 0.10 和 0.50。两次均成功，训练、验证、测试实际均为 **340 / 60 / 100**。[内置数据集](../../Packages/ExperimentCore/Sources/ExperimentCore/Catalog.swift#L46-L61)保留最后 100 条样本，[划分实现](../../Packages/NeuralEngine/Sources/NeuralEngine/Dataset.swift#L78-L115)仍校验传入比例，却在有保留集时忽略它。[比较逻辑](../../Packages/ExperimentCore/Sources/ExperimentCore/Record.swift#L117-L123)会把无效配置差异标记为划分变化。

保留独立测试集和现有分区隔离。建议区分固定测试集与按比例划分，前者不提供可变测试比例，并记录实际生效的样本数和 ID。回归时检查试图覆盖固定比例会得到明确反馈，相同 ID 的分区不因无效参数而被报告为不同。

### M-05　一次快速下降加微幅噪声被提示损失震荡

向已完成的回归摘要传入学习率 0.001，训练和验证损失均为 `[1.0, 0.1000, 0.1001, 0.1000, 0.1001, 0.1000]`。实测得到 `unstableLoss / possible`，建议检查缩放并尝试降低学习率。最后五轮振幅仅 0.0001。

[震荡规则](../../Packages/ResearchCore/Sources/ResearchCore/Researcher.swift#L75-L89)用整个窗口的极差判断幅度，方向反转次数则计入任意小波动。第一次下降贡献极差，后续噪声贡献反转。建议只统计达到绝对与相对幅度门槛的反转，并独立保留持续增长条件。新增快速收敛加噪声负例、真实大幅往复和持续增长正例。证据不足时不归因于学习率。

### M-06　列表读取重复完整恢复，延迟影响训练控制

Windows Release 下使用同一管理器顺序创建 10 个未训练的 `.demo(.mnist)` 实验，创建合计 3.96 秒。随后连续三次计时 `await manager.list()`，分别为 **2.962、3.065、3.063 秒**，中位数约 3.06 秒。此为本机小样本，不能外推到 Apple 设备。

[列表和详情](../../Packages/ExperimentCore/Sources/ExperimentCore/ExperimentManager.swift#L46-L73)对非活动记录逐个读取完整文件。同环境下[仓储加载](../../Packages/ExperimentCore/Sources/ExperimentCore/Repository.swift#L70-L80)还会加载数据、构造训练器、重算预处理并复核历史和洗牌。启动时又恢复一次。上述同步工作占用同一个 actor，排在后面的暂停和取消可能被延迟，未实测 UI 主线程卡顿。

建议列表只读带代号与完整性标记的轻量摘要，清楚区分摘要可读和快照已验证。详情及写入仍执行 H-02 所需校验，启动时复用已验证的恢复结果。用相同 10 条记录复测并统计读取快照与构造训练器次数，列表路径应为零次完整恢复。另测列表查询期间暂停请求的响应时间。

## 五、低优先级问题

### L-01　仅修改学习率会同时报告优化器变化

两个二维点实验固定种子 42、批量 8、训练 5 轮，Adam 学习率从 0.01 改到 0.02。实测差异为 `[.optimizer, .learningRate]`。[比较代码](../../Packages/ExperimentCore/Sources/ExperimentCore/Record.swift#L122-L123)先比较带学习率的完整枚举，再比较学习率。建议分开比较算法、其余超参数和学习率。回归应保证仅改学习率只标记一次，切换 SGD 和 Adam 仍标记算法改变。

### L-02　现有多分类梯度检验对中间输入列覆盖不足

[梯度夹具](../../Packages/NeuralEngine/Tests/NeuralEngineTests/GradientTests.swift#L64-L80)只填写第 0 和第 783 列，分类标签只取 0 和 1。MNIST 首层宽度为 4 时，3,136 个权重中有 3,128 个的数据梯度恒为零，开启 L2 后这些坐标只检验正则项。遍历全部坐标仍可能漏掉部分索引错误，本轮没有发现反向传播公式错误。

建议保留原有用例，补充固定种子的非零稠密输入、覆盖十类的标签、首中尾列非零梯度断言，并避开 ReLU 不可导点。验证中间列发生错位时独立 Double 参考检验能失败。

### L-03　重启后训练失败原因无法回溯

[错误处理](../../Packages/ExperimentCore/Sources/ExperimentCore/ExperimentManager.swift#L141-L166)把异常放在内存 `failures` 中。引擎错误能保存 `failed` 状态时，[持久化记录](../../Packages/ExperimentCore/Sources/ExperimentCore/Record.swift#L70-L86)仍没有原因字段。新管理器不能从文件还原原始错误。若保存本身失败，只能保留上次成功发布的状态。此项来自源码审查，未模拟真实磁盘耗尽。

建议为可落盘的失败增加可选错误码、操作、轮次和批次偏移，避免存储本机绝对路径。验证旧记录能兼容读取、引擎错误重开后仍可解释、写入失败不误报保存成功。

## 六、本次验证记录

环境为 Windows 11 build 26300、x86_64、Swift 6.4.4。下表为本轮实际运行结果。Debug 与 Release 运行相同用例，按 59 个测试计数，额外审计探针不计入通过数。

| 测试工程 | Debug 通过 / 失败 | Release 通过 / 失败 |
|---|---:|---:|
| Packages/NeuralEngine | 34 / 0 | 34 / 0 |
| Packages/StorageCore | 4 / 0 | 4 / 0 |
| Packages/ExperimentCore | 10 / 0 | 10 / 0 |
| Packages/ResearchCore | 7 / 0 | 7 / 0 |
| Tests/Integration | 4 / 0 | 4 / 0 |
| **合计** | **59 / 0** | **59 / 0** |

从仓库根目录用 PowerShell 复跑。每次都要核对 Swift Testing 的实际发现数，防止漏跑。

```powershell
$packages = @("Packages/NeuralEngine", "Packages/StorageCore",
              "Packages/ExperimentCore", "Packages/ResearchCore", "Tests/Integration")
foreach ($mode in @("release", "debug")) {
    foreach ($pkg in $packages) {
        swift test -c $mode --package-path $pkg --disable-automatic-resolution
        if ($LASTEXITCODE -ne 0) { throw "$pkg $mode 测试失败" }
    }
}
```

**数值与端到端结果**

- Release 梯度检验覆盖 18 组基础组合与 2 组深层网络，共 19,710 个参数坐标。独立 Double 中心差分最大归一化误差约 `4.63 × 10⁻⁸`，生产 Float 路径抽样最大值约 `9.71 × 10⁻⁵`。有效覆盖限制见 L-02。
- 固定夹具下二维点验证准确率为 100%，正弦验证 MSE 为 0.00647158、MAE 为 0.059752446，MNIST 子集验证准确率为 85%。这些是特定配置下的验证指标，不能当作独立测试集成绩。
- [四项集成测试](../../Tests/Integration/Tests/IntegrationTests/Workflow.swift)覆盖内置完成记录、完整工作流、损坏恢复和暂停重载。带噪声实验第 60 轮训练损失 0.3370、验证损失 0.7062，规则返回可能过拟合和类别混淆。仅凭最后一轮准确率无法得出过拟合结论，规则使用末三轮损失差。
- 另用 [InterruptionProbe](../../Tests/Integration/Sources/InterruptionProbe/Probe.swift) 的 Release 可执行文件，在同一个全新临时目录依次运行 `interrupt` 和 `resume`。第一进程在首轮写入后按设计以 73 退出。第二进程从第 1 轮续至第 30 轮，与重新训练的完整快照相等，退出码 0。该实验覆盖进程退出，未模拟写入中断电。
- 额外探针在仓库外的临时 SwiftPM 工程运行，通过本地包的公开接口操作独立临时库。H-01 和 M-01 直接改变临时文件。H-02、M-02、M-03 重新编码指定字段并用当前代号保存，验证逻辑不一致时的处理。M-05 使用合成摘要测试规则。上述探针未写入正式测试集，需在修复时转为回归测试。

## 七、后端验收顺序

1. **先保护存量实验。** 一起处理 H-01、H-02 和 M-01，固定正常、损坏、未知版本、异环境和恢复副本的读写行为。以健康实验始终可见、异常记录不能淘汰好备份、确认清理不会误删新代为验收条件。
2. **再保证比较和诊断有据可查。** 修正 M-02 至 M-05 与 L-01，统一训练频数、有效分区、恢复能力与差异标签。补足 L-02 的梯度样本与 L-03 的失败记录。
3. **最后验证交互所需的后端表现。** 修复 M-06，记录列表耗时和训练控制延迟。重跑两个构建模式的四包测试、联合测试、新增回归及双进程恢复，核对实际发现数和保存结果。完成后再进入 UI 阶段。

本次审计由 OpenAI Codex 辅助阅读源码、运行测试、编写仓库外临时探针并撰写本报告。仓库内仅新增此报告。未修改产品代码、正式测试、资源或配置，未进行人工签验、Apple 设备实测或最终参赛资格审查。
