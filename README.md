# Black Box

> 一个从零实现的小型神经网络实验台：**自己搭、自己跑、自己看，AI 只给建议。**

**阶段 4.6 已完成四个离线核心包及 BlackBoxApplication 应用接口包。** Windows 使用 Swift 6.4.4。应用界面和 Apple 平台接入尚未开始。参见[架构](Documentation/ARCHITECTURE.md)、[联合验收](Documentation/INTEGRATION_TEST_REPORT.md)和 [AI 使用记录](Documentation/AI_USAGE_LOG.md)。

在仓库根目录可离线执行以下命令。

```powershell
swift build --package-path Packages/NeuralEngine
swift test --package-path Packages/NeuralEngine
swift test --package-path Packages/StorageCore
swift test --package-path Packages/ExperimentCore
swift test --package-path Packages/ResearchCore
swift test --package-path Packages/BlackBoxApplication
swift test --package-path Tests/Integration -c release
```

## 后端调用与验收

仅导入 `BlackBoxApplication` 即可创建实验，订阅进度，按轮查询指标，读取权重、激活值和二维决策网格，并在确认建议后创建对照实验。图表由后续界面绘制。模型回看仅限实际保留的检查点。

- [应用接口示例](Documentation/APPLICATION_API_DESIGN.md) · [可视化约定](Documentation/VISUALIZATION_API_DESIGN.md) · [训练事件](Documentation/TRAINING_EVENT_API_DESIGN.md)
- [封板结果与完整测试记录](Documentation/BACKEND_FINALIZATION_REPORT.md)
- 单独运行演示流程可执行 `swift test --package-path Tests/Integration -c release --filter offlineApplicationDemo --disable-automatic-resolution`。

## 项目定位

Black Box 是一个从零实现的小型神经网络实验台。用户可以自行搭建小型全连接神经网络（MLP），调整训练参数，运行实验，观察训练过程和结果，并通过 AI Researcher 获得实验诊断与改进建议。

它**不是**：

- 通用深度学习框架——只服务小型 MLP 的学习与观察，不追求任意结构、算子覆盖或极致性能；
- 自动 AI 科学家——Researcher 只诊断、给建议，不改参数、不改引擎，也不自动调参；
- 现成训练框架的封装——核心训练逻辑自主实现，不用 CoreML 等框架代替。

## 技术路线

| 项目 | 选择 |
| --- | --- |
| 主开发环境 | Xcode 27 |
| 开发语言 | Swift |
| UI 框架 | SwiftUI，UI 层采用 MVVM |
| 项目组织 | 模块化单体（Modular Monolith） |
| 模块管理 | Swift Package Manager（本地包） |
| 神经网络引擎 | 自主实现；可研究使用 Apple Accelerate 等底层数学加速库，但不作为现成引擎 |

## 目录结构

```
black-box/                    # 本仓库根即项目根
├── App/                      # 应用入口、导航、依赖装配（组合根）
├── Features/                 # 五个功能模块（SwiftUI + MVVM，属于 App target）
│   ├── Dashboard/            # 概览与入口
│   ├── NetworkBuilder/       # 搭建网络、配置训练参数
│   ├── TrainingMonitor/      # 曲线、训练/验证对比、混淆矩阵、可选热力图
│   ├── ExperimentManager/    # 实验列表、保存、复现、并排比较
│   └── Researcher/           # 展示诊断、证据与建议
├── Packages/                 # 五个本地 Swift Package（纯逻辑，不依赖 UI）
│   ├── NeuralEngine/         # 神经网络计算、同步训练、指标与快照
│   ├── ExperimentCore/       # 实验配置、后台任务编排、实验记录与只读摘要
│   ├── ResearchCore/         # 本地规则/统计诊断，只读（含 Tests/）
│   ├── BlackBoxApplication/  # 实验、训练、分析的统一调用入口
│   └── StorageCore/          # 分代持久化、校验与恢复（含 Tests/）
├── Resources/                # 资源与内置示例数据集
├── Documentation/            # 架构、路线图、测试策略、环境记录、决策记录
└── Tests/                    # 联合测试与后续应用层测试：App 级集成验收与 Feature 的 ViewModel 单测
```

说明：

- [ROADMAP](Documentation/ROADMAP.md) 和初始架构保留为历史规划。阶段三采用 Float，由 NeuralEngine 负责同步训练和指标，先在 Windows 验证核心包，再接入 Apple 平台。
- 核心包自己的单元测试按 SwiftPM 惯例放在 `Packages/<Name>/Tests/<Name>Tests/`（SwiftPM 要求测试源文件位于包目录内）；根目录 `Tests/Integration` 放独立验收工程，其余根测试目录留给应用层。原因见 [TESTING.md](Documentation/TESTING.md)。

## MVP 功能范围

1. **NeuralEngine**：自主实现前向传播、反向传播；ReLU / Sigmoid / Tanh；MSE / 交叉熵；SGD / Adam；L2 正则化；数值梯度检验。
2. **NetworkBuilder**：1～3 个隐藏层，每层 4～64 个神经元，可配置激活函数和训练参数。
3. **TrainingMonitor**：Loss 曲线、Accuracy 曲线、训练集与验证集对比、混淆矩阵，可选权重与激活值热力图。
4. **ExperimentManager**：保存实验配置和结果、实验复现、实验列表、两个实验并排比较。
5. **AI Researcher**：读取结构化实验记录，分析训练表现，输出诊断、证据和建议；不自动修改参数，不直接修改 NeuralEngine；第一版只用本地规则和统计分析，不依赖在线大模型。

以上即为 MVP 的全部范围。模块职责、依赖规则与数据流见 [ARCHITECTURE.md](Documentation/ARCHITECTURE.md)；四周计划见 [ROADMAP.md](Documentation/ROADMAP.md)。

## 开发纪律

- 不擅自扩大 MVP 范围，不提前引入复杂架构，不为追求代码量添加无用功能。
- 核心数学计算必须可验证：数值梯度检验是引擎代码进入主干的准入门槛。
- 模块之间通过明确接口通信；依赖方向只能由外层指向内层。
- Researcher 只读：不允许直接修改引擎，也不允许自动修改参数。
- 所有重要技术决策记录在 `Documentation/decisions/`。

## 文档索引

| 文档 | 内容 |
| --- | --- |
| [Documentation/ARCHITECTURE.md](Documentation/ARCHITECTURE.md) | 架构风格、模块职责、依赖规则、数据流与接口原则 |
| [Documentation/ROADMAP.md](Documentation/ROADMAP.md) | 四周开发计划、每周出口标准、风险与缓冲 |
| [Documentation/TESTING.md](Documentation/TESTING.md) | 测试目录规划与各模块测试策略 |
| [Documentation/ENVIRONMENT.md](Documentation/ENVIRONMENT.md) | 初始化时的环境检查结果与已知环境风险 |
| [Documentation/decisions/0001-initial-architecture.md](Documentation/decisions/0001-initial-architecture.md) | 初始架构决策记录（ADR 0001） |
| [Documentation/decisions/0002-license-mitnc.md](Documentation/decisions/0002-license-mitnc.md) | 许可证选型决策记录（ADR 0002，MITNC-1.1） |

## 许可证

本项目采用 [MIT + No Capture License（MITNC-1.1）](https://github.com/the-shop/mitnc)，许可证全文见 [LICENSE](LICENSE)，SPDX 标识符 `LicenseRef-MITNC-1.1`。

- 对个人和非排除方，它是 MIT 式的宽松许可：可免费使用、复制、修改、合并、发布、分发、再许可和/或出售，并保留标准免责声明。
- 它**排除**的是一类主体：训练或委托训练通用/基础模型的机构中，对公开模型施加**非对称研究限制**（对外按策略、分类器或能力上限阻断或削弱合法的科研、软件、防御性安全或 AI/ML 研究，内部却有不受限的模型），或设置**非对称 VIP 门槛**（把前沿能力只开放给受邀、审核或政府挑选的专属群体，而公众无法按公开条件获得基本同等的能力）。排除是前瞻性的，不追溯已合规取得的副本。
- 它属于 source-available（不是 OSI 认可的开源许可）：保留版权声明、许可证全文与 SPDX 标识，且在排除方之外允许一切用途；对排除方保留全部文本与数据挖掘权及一切权利。

完整条款以 [LICENSE](LICENSE) 为准；选型理由见 [ADR 0002](Documentation/decisions/0002-license-mitnc.md)。
