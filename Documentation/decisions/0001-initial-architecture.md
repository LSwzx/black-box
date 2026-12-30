# 0001 · 初始架构决策

- 状态：已采纳（初始化阶段）
- 日期：2026-12-30
- 范围：Black Box 仓库初始化与 MVP 阶段的架构基线
- 相关：[ARCHITECTURE.md](../ARCHITECTURE.md) · [TESTING.md](../TESTING.md) · [ROADMAP.md](../ROADMAP.md) · [ENVIRONMENT.md](../ENVIRONMENT.md)

## 背景

Black Box 是一个从零实现的小型神经网络实验台，核心理念是"自己搭、自己跑、自己看、AI 只给建议"。仓库为空，正式开发尚未启动。在写第一行 Swift 代码之前，先把技术路线、模块边界和几条容易走偏的规矩固定下来，避免后续返工与范围膨胀。

本记录汇总初始化阶段定下的决策。每条决策都附了理由与复审条件；将来若要改变，另起新 ADR 取代对应条目。

## 决策

### D1 · 模块化单体：一个 App target + 四个本地 Swift Package

**决定**：核心逻辑拆成 `Packages/NeuralEngine`、`Packages/ExperimentCore`、`Packages/ResearchCore`、`Packages/StorageCore` 四个本地 Swift Package，各自有 `Package.swift` 与测试；`App/` 与 `Features/<Feature>/` 作为 Xcode App target 内的源码目录，**不再**各拆一个包或工程。

**理由**：SPM 在编译期强制声明依赖，正好用来守住"Researcher 不碰引擎"这类边界；相比多工程或微服务，模块化单体对个人项目最简单。

**不选**：单 target 大工程（边界只靠自觉，不可验证）；每个 Feature 一个包（MVP 规模下收益小于维护成本，确有需要时再提升，见 D9）。

### D2 · UI 层：SwiftUI + MVVM

**决定**：每个 Feature 由 SwiftUI `View` 与 `@MainActor` 的 `ViewModel` 组成。ViewModel 暴露状态和意图方法，依赖由初始化注入（协议或闭包）；View 只做渲染与转发，不写业务规则。

**理由**：任务书指定。SwiftUI 与 MVVM 是 Xcode 27 下最直接的个人开发组合，ViewModel 也让表单校验、指标映射、比较逻辑可以脱离界面做单元测试。

### D3 · 神经网络引擎：完全自主实现，`Double` 起步，Accelerate 只作可选底层加速

**决定**：前向/反向传播、ReLU/Sigmoid/Tanh、MSE/交叉熵、SGD/Adam、L2 正则化、数值梯度检验全部由 `NeuralEngine` 自主实现，不使用 CoreML、BNNS 训练图或任何第三方训练库代替核心训练逻辑。核心数值初版统一用 `Double`。Apple Accelerate（BLAS/vDSP 等）可以在**不改变测试结果**的前提下用于最底层的向量运算，但不得让它充当"现成引擎"。

**理由**：核心数学必须可验证；`Double` 给数值梯度检验足够的信噪比；Accelerate 留作性能选项而非起点。

**复审条件**：性能瓶颈出现且 `Float` 精度经测试可接受时，另立 ADR；在没有任何结果之前不预先引入加速框架。

### D4 · 引擎只管计算；训练编排归 ExperimentCore

**决定**：`NeuralEngine` 只做计算原语（拓扑与参数、前向、反向、激活、损失、优化器、L2、梯度检验），不接触数据集、epoch 循环、指标统计、存储、UI 与并发调度。数据集划分、批次、epoch 循环、指标与混淆矩阵、进度与取消都由 `ExperimentCore` 负责；训练在后台任务中运行，进度节流后上报给主 Actor。

**理由**：引擎越纯越好测（确定性种子 + 纯计算）；编排逻辑放在一起才能被单独约束和复现。

### D5 · 实验记录：`Codable` JSON + `schemaVersion`，StorageCore 只做通用文件存储

**决定**：`ExperimentConfig`、`ExperimentResult`、`ExperimentRecord` 等值类型定义在 `ExperimentCore`，用 `Codable` 持久化为 JSON。每个实验一个文件，外层信封带 `schemaVersion`。`StorageCore` 只提供原子写入、读取、列举、删除等原语，不理解"实验"语义。MVP 不引入数据库、云同步或 CoreData。

**理由**：数据量小；JSON 可读、可 diff、方便排错；schema 版本为迁移留口；存储与业务解耦后两层都能单独测试。

**结果**：复现必须是"用记录里的配置重跑"——因此配置里必须含随机种子与数据集标识/版本，训练期间不得引入配置之外的随机性。

### D6 · AI Researcher：本地只读规则/统计引擎

**决定**：
- `ResearchCore` 第一版仅基于本地确定性规则和统计分析，不联网、不调用在线大模型；
- `ResearchCore` 只依赖 `ExperimentCore` 的数据模型，**不依赖 `NeuralEngine`**；
- 只接受不可变的实验记录（或两条记录用于比较），输出 `DiagnosisReport`：每条 `Finding` 含诊断、证据（指标名 + 数值 + 涉及的 epoch 或混淆矩阵模式）、建议；
- 不接收引擎、训练器、可写仓库或任何可变句柄；不自动修改参数、不写回配置、不触发训练；`Researcher` 界面也不提供"一键应用建议"的入口。

**理由**：任务书明确要求。在依赖层（不依赖引擎）、数据层（只收不可变记录）和交互层（无自动应用入口）三处同时封死，比只靠口头约定可靠。

**行为约束**：每条诊断必须给出可核对的证据，不给无证据的结论；证据不足时明确说"证据不足"。

### D7 · 测试：Swift Testing；测试位置跟随 SwiftPM 约束；更严格的数学门槛

**决定**：
- 测试框架用 Xcode 自带的 Swift Testing；不引入第三方测试框架。
- 四个核心包的单元测试放在各自包内 `Packages/<Name>/Tests/<Name>Tests/`：SwiftPM 要求 target 源文件在包根目录内，`Packages/<Name>/Package.swift` 无法引用仓库根的 `Tests/`。
- 仓库根 `Tests/` 用于应用层测试：`Tests/AppTests/`（集成/验收）与 `Tests/FeatureTests/`（ViewModel 单测）。
- 数值梯度检验（中心差分对照解析梯度）是引擎代码进入主干的准入门槛。

**理由**：遵循工具约束，就近测试，单包 `swift test` 即可验证。与任务书草图（根 `Tests/` 下对应各包）的差异是工具限制所致，已同步写在 [TESTING.md](../TESTING.md)。

### D8 · 初始化阶段不提交工程文件与 Swift 源码

**决定**：本次初始化只提交文档、`.gitignore` 与带 `.gitkeep` 的目录骨架。不创建 `BlackBox.xcodeproj`、`Package.swift`、`Package.resolved`、任何 Swift 源文件、测试目标或 CI 工作流——它们在第 1 周随代码一起建立并提交（见 ROADMAP）。`.gitignore` 已按 Xcode / SwiftPM / macOS 惯例提前准备好。

**理由**：没有代码时工程文件无法验证，空壳配置可能把错误固化；任务书也明确本阶段不开始功能开发。

### D9 · 仓库根即项目根；Feature 暂不拆包

**决定**：任务书草图中的 `BlackBox/` 就是本仓库根，不再多套一层同名目录。Feature 暂时只是 App target 里的目录（靠约定与本文件约束依赖方向），不每个都拆成独立包。

**复审条件**：若出现 Feature 互相 import、编译时间明显变差或某个 Feature 需要独立复用，再把它提升为本地包并补充依赖声明。

## 未决问题（不阻塞初始化，但在对应阶段前必须定）

| 问题 | 影响 | 计划解决时间 |
| --- | --- | --- |
| Xcode 27 的访问方式（本机/云 Mac/CI） | 第 1 周建工程与 UI 全部依赖它 | 启动前，见 [ENVIRONMENT.md](../ENVIRONMENT.md) |
| 目标平台：macOS / iPadOS / 双平台 | Xcode target、窗口与交互、热力图呈现 | 第 1 周建工程前 |
| 内置数据集选型（任务书未指定） | Accuracy 与混淆矩阵依赖分类数据集；配置里的数据集标识与版本 | 第 1 周末定选型，第 2 周落地 |
| 交叉熵与输出层的配合约定（是否 softmax + 交叉熵） | 损失接口与梯度检验的测试矩阵 | 第 1 周，引擎接口定稿时写入新 ADR |
| 许可证 | 公开仓库的授权方式 | 已定（2026-12-30）：MITNC-1.1，见 [ADR 0002](0002-license-mitnc.md) |

## 后续 ADR 预告

编号 `0002` 已由许可证选型占用（见 [0002-license-mitnc.md](0002-license-mitnc.md)）。其余预计会出现：`0003` 引擎接口与损失/输出层约定（W1）、`0004` 数据集选型与 `ExperimentRecord` 字段（W2）、`0005` Researcher 规则清单与证据格式（W4）。新 ADR 按序号命名，格式与本文件一致。
