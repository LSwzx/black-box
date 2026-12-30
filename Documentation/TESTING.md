# 测试策略与测试目录规划

> 状态：规划，2026-12-30。**目前没有创建任何测试目标或测试代码**，只有目录占位。
> 关联：[ARCHITECTURE.md](ARCHITECTURE.md) · [ROADMAP.md](ROADMAP.md) · [ADR 0001](decisions/0001-initial-architecture.md)

## 1. 原则

- **核心数学必须可验证**：没有通过数值梯度检验的前向/反向、激活、损失、优化器不进主干。
- **测试与功能同周落地**：ROADMAP 里每条出口标准都要有可复跑的自动化测试对应。
- **只测值得测的**：数值、边界、复现性用测试钉死；UI 外观不做自动化指标。
- **确定性**：测试不联网、不读系统时间、不写真实用户目录；所有随机都给固定种子。
- **不追代码量**：覆盖率只作参考。目标：`NeuralEngine` 核心数学行覆盖 ≥ 90%；其余包按行为覆盖；UI 不设覆盖率要求。
- 框架：使用 Xcode 自带的 **Swift Testing**（`import Testing`），不引入第三方测试框架、快照库或覆盖率服务。

## 2. 目录规划

**SwiftPM 的硬约束**：每个 target 的源码必须在包根目录内，`Packages/<Name>/Package.swift` 不能引用仓库根的 `Tests/`。因此测试分两层：

- **核心包单元测试** → 包内，按 SwiftPM 默认位置 `Packages/<Name>/Tests/<Name>Tests/`，各包可独立 `swift test`；
- **应用层测试** → 仓库根 `Tests/`，由 Xcode 工程的测试 target 承载（依赖 App target 与各本地包）。

```
black-box/
├── Packages/
│   ├── NeuralEngine/
│   │   ├── Package.swift                       （第 1 周建立）
│   │   ├── Sources/NeuralEngine/               （第 1 周起）
│   │   └── Tests/NeuralEngineTests/            ✅ 目录已建（占位）
│   ├── ExperimentCore/
│   │   ├── Package.swift
│   │   ├── Sources/ExperimentCore/
│   │   └── Tests/ExperimentCoreTests/          ✅ 目录已建（占位）
│   ├── ResearchCore/
│   │   ├── Package.swift
│   │   ├── Sources/ResearchCore/
│   │   └── Tests/ResearchCoreTests/            ✅ 目录已建（占位）
│   └── StorageCore/
│       ├── Package.swift
│       ├── Sources/StorageCore/
│       └── Tests/StorageCoreTests/             ✅ 目录已建（占位）
└── Tests/                                      ✅ 目录已建（应用层）
    ├── AppTests/                               # App 级集成/验收测试（不经过 UI 或经 ViewModel）
    └── FeatureTests/                           # 五个 Feature 的 ViewModel 单测
```

> 与任务书草图的差异：任务书把 `Tests/` 画在根目录。因上述 SwiftPM 约束，四个包的单元测试改为放在各自包内；根 `Tests/` 保留，用于应用层测试。这样每个包都能独立测试，也更符合 SwiftPM 惯例。

## 3. 各模块测什么

### 3.1 NeuralEngine（最高优先级）

**数值梯度检验（准入门槛）**
- 对所有组合：3 种激活（ReLU、Sigmoid、Tanh）× 2 种损失（MSE、交叉熵）× 带/不带 L2，比较反向传播解析梯度与中心差分数值梯度；
- 覆盖不同宽度（如 4、16）与层数（1、2、3 个隐藏层）；权重随机初始化并固定种子；
- 判定：相对误差 ≤ 1e-6（`Double`，首轮实测后可校准，改动须记录）。

**逐项对照**
- 前向：手算小网络（如 2-2-1）逐值比对；
- 激活/损失：解析式对照（如 `sigmoid(0)=0.5`、`tanh'(0)=1`）与边界情况（极大/极小输入、ReLU 在 0 附近、交叉熵对 `log(0)` 的保护与 softmax 数值稳定）；
- 优化器：SGD、SGD+L2、Adam 第 1、2 步的单参数更新与手算一致；L2 梯度项单独验证；
- 初始化：同 seed 参数完全一致，不同 seed 不同。

**行为级冒烟**
- 在小数据集（如 XOR、可分二维点）上训练若干 epoch，loss 明显下降、准确率达标（阈值写死在测试里，避免抖动）。

**不测**：耗时/吞吐断言（避免 CI 抖动）；性能基准只在需要时单独记录，不作为门禁。

### 3.2 ExperimentCore

- **配置校验**：隐藏层 0 或 4 被拒、1～3 接受；每层神经元 3 或 65 被拒、4 或 64 接受；非法学习率、epoch 数、验证集比例给出明确错误。
- **训练编排**：每个 epoch 的指标数量与顺序正确；验证集不参与梯度更新；批次划分覆盖全量样本。
- **指标统计**：accuracy、loss 聚合、混淆矩阵用手算样例对照（行和 = 该类样本数，对角 = 预测正确数）。
- **复现性**：同一 `ExperimentRecord.config` 跑两次结果逐项一致；换 seed 结果不同（统计上可观察的差异）。
- **记录编解码**：`ExperimentRecord` 编解码往返相等；缺少字段或 schema 版本不支持时给出可读错误。
- **取消**：取消后不再产出指标，记录状态为已取消（若该周实现了取消）。

### 3.3 ResearchCore（只读规则引擎）

- **规则夹具**：每条诊断规则至少 1 个正例 + 1 个负例，用构造的 `ExperimentRecord` 触发；断言 Finding 的类别、严重度与**证据里的具体数值**。
- **典型场景**：正常收敛 → 无高严重度诊断；过拟合 → 训练/验证差距证据正确；学习率过大 → loss 震荡/发散证据正确；学习率过小或欠拟合 → 证据正确。
- **契约**：每条 Finding 必须带非空证据与非空建议；严重度排序稳定；输入记录不被修改（值类型 + 测试确认）；
- **边界**：空历史、仅 1 个 epoch、全部预测为同一类时不崩溃，返回"证据不足"类结论；
- **结构约束**：`ResearchCore` 不依赖 `NeuralEngine`（其 `Package.swift` 依赖清单可查），测试代码中不出现引擎类型；测试范围内不存在写回配置或调用训练的 API。

### 3.4 StorageCore

- 写入/读取/列举/删除的往返正确；列举顺序稳定；不存在的 ID 返回明确错误；
- 损坏的 JSON、版本号更高的信封 → 明确报错，不静默覆盖原文件；
- 写入为原子操作（写到临时文件再替换），模拟中途失败不留下半个文件；
- 测试一律使用临时目录，不接触真实应用数据目录。

### 3.5 Features（ViewModel 层）

- **NetworkBuilder**：范围边界校验与 `ExperimentCore` 的校验一致；产出的 `ExperimentConfig` 合法。
- **TrainingMonitor**：指标序列到视图状态的映射（训练/验证分开取数、空态、运行中、完成）。
- **ExperimentManager**：列表排序与命名；"复现"传入的配置与原实验一致；并排比较的配对与配置差异结果。
- **Researcher**：加载/空/错误状态；报告中诊断—证据—建议一一对应；确认界面不存在自动写回参数或触发训练的路径。
- **Dashboard**：最近实验与空态。

SwiftUI View 本身：MVP 阶段靠 Xcode Preview 与手动验收，不做快照测试。

### 3.6 App 级集成（`Tests/AppTests`）

- 用内置数据集与固定 seed 跑通主链路：`配置 → 训练 → 保存 → 列表 → 复现 → 比较 → 诊断`；
- 断言：复现结果与原始记录一致；诊断只读（原始记录在诊断前后不变）；整条链路控制在秒级。

## 4. 测试数据与夹具

- 夹具优先在测试代码内联构造（微型网络、4～16 个样本的微型数据集），不依赖网络下载；
- 固定种子、阈值常量集中在各包测试辅助文件中，便于复审；
- 需要真实数据集的冒烟测试只用 `Resources/` 里随仓库内置的数据。

## 5. 运行方式（第 1 周接入后生效）

| 场景 | 命令 |
| --- | --- |
| 单个核心包 | `swift test --package-path Packages/NeuralEngine` |
| 全部测试 | Xcode `Cmd+U`，或 `xcodebuild test -scheme BlackBox -destination '<本机或模拟器>'` |
| CI | GitHub Actions `xcode-27` runner，每次 push / PR 跑全量；公开仓库的标准 GitHub-hosted runner 免费（见 [ENVIRONMENT.md](ENVIRONMENT.md)） |

## 6. 明确不做

- 不引入第三方测试框架、快照测试库、外部覆盖率服务；
- 不做性能基准门禁；
- 不做 UI 像素级快照测试；
- 不为追求覆盖率给 UI 或简单数据结构写无意义断言。
