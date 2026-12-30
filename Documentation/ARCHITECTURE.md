# Black Box 架构说明

> 状态：初始化阶段（2026-12-30）。本文固定的是**模块职责、依赖方向与数据流**；具体的类型名与协议签名会在正式开发中随代码落地，不在初始化阶段冻结。

## 1. 架构风格

- **模块化单体（Modular Monolith）**：一个 Xcode App target（`App/` + `Features/`）+ 四个本地 Swift Package（`Packages/`）。无服务端、无多进程、无插件系统。
- **UI 层 MVVM**：每个 Feature 由 SwiftUI `View` + `@MainActor` `ViewModel` 组成。View 只做声明式渲染与转发用户意图，业务判断和状态转换在 ViewModel 及其注入的服务里。
- **单向依赖**：依赖只能由外层指向内层；核心包之间是树状结构，不允许环。
- **只读的 Researcher**：诊断模块在依赖和数据流两个层面都拿不到引擎或可写存储，因此"自动改参数"在结构上不可达。

相关决策见 [decisions/0001-initial-architecture.md](decisions/0001-initial-architecture.md)。

## 2. 模块总览

```
App/（组合根：入口、导航、依赖装配）
└── Features/（SwiftUI + MVVM）
    ├── Dashboard ──────────────▶ ExperimentCore
    ├── NetworkBuilder ─────────▶ ExperimentCore
    ├── TrainingMonitor ────────▶ ExperimentCore
    ├── ExperimentManager ──────▶ ExperimentCore
    └── Researcher ─────▶ ResearchCore ─────▶ ExperimentCore（仅记录模型）
                                                   │
                              ┌────────────────────┴────────────────────┐
                              ▼                                         ▼
                         NeuralEngine                              StorageCore
```

依赖方向（箭头 = "依赖 / import"）：

```
App ──▶ Features/* ──▶ Packages/*
App ──▶ Packages/*（装配具体实现）

ExperimentCore ──▶ NeuralEngine
ExperimentCore ──▶ StorageCore
ResearchCore   ──▶ ExperimentCore（仅记录等数据模型）
NeuralEngine   ──▶ （无内部依赖）
StorageCore    ──▶ （无内部依赖）
```

## 3. 依赖规则

1. `NeuralEngine` 与 `StorageCore` 不依赖任何内部模块。
2. `ExperimentCore` 依赖 `NeuralEngine` 与 `StorageCore`，是唯一把它们组合成"训练"的模块。
3. `ResearchCore` 只依赖 `ExperimentCore` 的数据记录类型，**不依赖 `NeuralEngine`**。
4. Feature 之间不互相 import；跨功能的跳转与数据传递由 `App/` 的路由与装配完成。
5. `App/` 是唯一的组合根：创建具体实现并注入 ViewModel；`App/` 自身不放业务规则。
6. 允许的 Feature → Package 依赖：

   | Feature | 可依赖的包 |
   | --- | --- |
   | Dashboard | ExperimentCore |
   | NetworkBuilder | ExperimentCore |
   | TrainingMonitor | ExperimentCore |
   | ExperimentManager | ExperimentCore |
   | Researcher | ResearchCore、ExperimentCore（只读记录） |

7. 禁止：Feature 直接创建网络、直接读写文件、直接调用存储原语；核心包反向依赖 UI 或 `App/`。
8. `NeuralEngine` 不 import SwiftUI、不 import `StorageCore`，是纯计算库（只用 Foundation 的数学函数）；`StorageCore` 不理解"实验"语义。
9. 接口归属：能力由声明该能力的包定义协议（例如实验的保存/读取/列出由 `ExperimentCore` 定义仓库接口，具体实现在 `ExperimentCore` 内基于 `StorageCore` 完成），Feature 的 ViewModel 依赖协议而不是具体类型。

## 4. 模块职责

### 4.1 NeuralEngine（包）

**负责**

- MLP 拓扑与参数容器：输入层、1～3 个隐藏层、输出层；每层的权重与偏置。
- 确定性参数初始化（显式随机种子）。
- 前向传播、反向传播。
- 激活函数及其导数：ReLU、Sigmoid、Tanh。
- 损失函数：MSE、交叉熵（含与输出层的配合约定，如 softmax + 交叉熵；W1 定稿并写入 ADR）。
- 优化器：SGD、Adam（含学习率等超参）。
- L2 正则化：作为损失/梯度项作用于权重，不是单独的层。
- 数值梯度检验工具：给定标量损失，用中心差分对照解析梯度。

**不负责**

- 数据集加载、划分、批次采样、epoch 循环、早停。
- 指标统计（accuracy、混淆矩阵等）。
- 持久化、诊断、UI、并发调度。

**依赖**：无内部依赖。可选用 Apple Accelerate 做最底层向量运算，但必须保持与参考实现数值一致的测试；初版核心计算使用 `Double`，便于数值梯度检验。

### 4.2 ExperimentCore（包）

**负责**

- `ExperimentConfig`：一次实验的完整、可序列化描述，至少包含——隐藏层数（1～3）与每层神经元数（4～64）、各层激活函数、损失函数、优化器及其超参（学习率、L2 系数、批次大小、epoch 数等）、随机种子、数据集标识与版本、验证集划分比例。
- 配置校验：范围与组合合法性检查，返回明确的错误，而不是在训练中途失败。
- 训练编排：把 `ExperimentConfig` 映射为 `NeuralEngine` 的网络与超参，执行小批量训练循环，按 epoch 收集训练集/验证集指标（loss、accuracy）以及最终混淆矩阵；支持进度上报与取消。
- 实验记录：`ExperimentResult` / `ExperimentRecord`（值类型，`Codable`），含配置、指标历史、混淆矩阵、耗时/时间等元数据，是存储、展示、比较、诊断共用的唯一数据契约。
- 复现：同一 `ExperimentRecord.config`（含种子与数据集版本）重跑必须得到一致结果。
- 定义仓库接口（保存、读取、列出、删除）与训练服务接口，供 Feature 依赖。

**不负责**

- UI、图表格式化。
- 诊断规则与建议（属于 ResearchCore）。
- 底层矩阵/梯度实现（属于 NeuralEngine）。
- 具体文件格式细节（属于 StorageCore）。

**依赖**：NeuralEngine、StorageCore。

### 4.3 ResearchCore（包）

**负责**

- 只读地分析一条（比较场景可为两条）实验记录：基于本地规则与统计，识别典型训练问题，例如过拟合、欠拟合/容量不足、学习率过大或过小、训练不稳定、梯度消失/爆炸、L2 过强等（具体规则清单在开发第 4 周定稿）。
- 输出 `DiagnosisReport`：一组 `Finding`，每条包含——
  - **诊断**：问题类别与严重度；
  - **证据**：引用的指标名称、数值、epoch 区间或混淆矩阵模式，可被用户核对；
  - **建议**：面向用户的改进方向（文字或结构化描述），仅作参考。
- 第一版完全基于本地确定性逻辑，不联网、不调用在线大模型。

**不负责 / 明确禁止**

- 不接收引擎、训练器、可写仓库或任何可变句柄；输入只有不可变的记录值，输出只有报告值。
- 不自动修改参数、不写回配置、不触发训练、不直接或间接修改 `NeuralEngine`。
- 不替代用户决策：Researcher 功能不提供"一键应用建议直接改配置"的路径；用户要改，必须自己在 NetworkBuilder 里改。
- 不下无证据的结论：每条 `Finding` 必须带证据。

**依赖**：ExperimentCore（只读取其记录等数据模型）。

### 4.4 StorageCore（包）

**负责**

- 本地 JSON 文件存储原语：定位应用数据目录、原子写入、读取、列举、删除。
- 文件信封：包含 `schemaVersion` 等元信息，为后续格式迁移留出余地。
- 泛型编解码接口；错误类型清晰（不存在、损坏、版本不支持）。

**不负责**

- 不理解实验、配置、诊断等业务字段。
- MVP 不引入 SQLite、CoreData、CloudKit 或任何数据库/同步。

**依赖**：无内部依赖。

### 4.5 Features（App target 内的五个功能目录）

| Feature | 负责 | 不负责 |
| --- | --- | --- |
| **Dashboard** | 首页概览：最近实验入口、各功能导航、空态引导 | 任何训练或分析逻辑 |
| **NetworkBuilder** | 配置表单：隐藏层 1～3、每层 4～64 神经元、激活函数、损失、优化器与训练参数、数据集与验证集比例、随机种子；即时校验；产出 `ExperimentConfig` 并交给训练或保存 | 不执行训练、不写文件、不做诊断 |
| **TrainingMonitor** | 展示运行中与已完成实验的观测结果：Loss 曲线、Accuracy 曲线、训练集 vs 验证集对比、混淆矩阵；可选的权重与激活值热力图 | 不做统计推断或建议；不修改配置；热力图是可选加分项，不阻塞 MVP |
| **ExperimentManager** | 实验列表、保存与命名、复现（用同一配置重新运行）、两个实验并排比较（配置差异 + 指标并列） | 不做诊断（诊断归 Researcher） |
| **Researcher** | 对选定实验触发分析，展示诊断、证据与建议；明确标注"仅供参考，不会自动修改参数" | 不自动改参数、不改引擎、不写回配置 |

### 4.6 App（组合根）

**负责**：应用入口（`@main`）、窗口与导航路由、依赖装配（构造具体仓库/训练服务/诊断实现并注入各 ViewModel）、全局状态（如当前选中的实验 ID）与错误呈现策略。

**不负责**：任何业务规则、计算、文件读写细节。

## 5. 数据流

```
网络配置 ──▶ NetworkBuilder ──▶ ExperimentConfig（校验通过）
                                      │
                                      ▼
                     ExperimentCore 训练编排（后台任务）
                         │                     │
                         │ 逐步调用             │ 每 epoch 聚合
                         ▼                     ▼
                   NeuralEngine         EpochMetrics（train/val loss、accuracy）
                         │                     │
                         └──────────┬──────────┘
                                    ▼
                            ExperimentRecord ──▶ StorageCore（JSON 落盘）
                                    │
              ┌─────────────────────┼────────────────────────┐
              ▼                     ▼                        ▼
      TrainingMonitor       ExperimentManager         ResearchCore（只读）
      （曲线/混淆矩阵）      （列表/复现/比较）         （规则+统计 → DiagnosisReport）
                                                              │
                                                              ▼
                                                          Researcher
                                                          （诊断/证据/建议）
```

要点：

- **配置只从 NetworkBuilder 或 ExperimentManager 产生**；训练过程不会偷偷改配置。
- **记录是唯一的数据契约**：训练产出记录，存储保存记录，展示读取记录，复现读取记录，诊断读取记录。UI 之间不直接传模型对象。
- **复现 = 用记录里的配置重新训练**：因此记录里必须包含种子与数据集标识/版本，且训练过程不得引入配置之外的随机性。
- **诊断是旁路**：Researcher 读取记录并产出报告，不回流到训练或配置。

## 6. 接口与并发原则

- 跨模块边界只传值类型（`struct` / `enum`），可持久化的类型遵守 `Codable`，跨并发域传递的类型遵守 `Sendable`。
- 协议定义在能力所属的模块；`App/` 负责选择具体实现并注入。
- 训练在后台执行，不阻塞主线程；`ViewModel` 位于主 Actor，只接收节流后的进度更新。
- 取消通过结构化并发的任务取消传播；取消后的记录标记为未完成/已取消，不参与正常比较与诊断。
- `NeuralEngine` 本身不感知并发、不感知 UI，只做同步计算。
- 错误：各包使用各自明确的错误类型；在进入 UI 前映射为用户能看懂的信息。

## 7. 持久化布局（计划）

- 位置：应用数据目录下的 `Experiments/` 子目录，每个实验一个 JSON 文件（文件名含实验 ID）。
- 信封：`schemaVersion`、`kind`、`savedAt`、`record`；读取时先校验版本再解码。
- 每个实验一条完整记录（配置 + 结果），自包含，可单独拷贝与复现。
- 具体字段在开发第 2 周随 `Codable` 类型定稿并记入 ADR。

## 8. 演进边界

以下情况才值得调整架构（届时另开 ADR）：

- 某个 Feature 出现明确独立的复用/构建需求，再考虑把该 Feature 提升为独立 Swift Package；
- 实验记录多到 JSON 目录不够用，才考虑引入数据库（MVP 明确不用）；
- 超出 MLP（如卷积、循环网络）不属于 MVP，不在四周计划内。
