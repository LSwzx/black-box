# Black Box 架构说明

阶段 4.6 沿用模块化单体。Windows 端有四个 SwiftPM 核心包、一个应用接口包和一个仅供验收的测试工程。Apple 应用、SwiftUI 和 MVVM 仍是后续计划。旧版 [初始决策](decisions/0001-initial-architecture.md) 的 D3、D4、D5 已由下列实测方案更新。

五包与联合工程的部署下限统一为 macOS 13、iOS / iPadOS 16，覆盖训练计时和事件节流使用的 `ContinuousClock`。Windows 可运行 `./Tests/CheckPlatforms.ps1` 校验 SwiftPM 解析结果。Apple SDK 编译与设备运行仍待实测。

## 1. 依赖方向

箭头表示编译依赖。ExperimentRecords 是 ExperimentCore 包内的独立库目标，只有值类型。

```text
ExperimentCore ─┬─▶ NeuralEngine
                ├─▶ StorageCore
                └─▶ ExperimentRecords ◀─ ResearchCore

BlackBoxApplication ─▶ ExperimentCore、ResearchCore、NeuralEngine、StorageCore
Tests/Integration ─▶ 五个包（仅测试）
未来 App ─▶ Features ─▶ BlackBoxApplication
```

NeuralEngine 和 StorageCore 不依赖其他项目包。ResearchCore 的生产目标只依赖 ExperimentRecords 产品，不持有训练控制服务、存储或模型。Feature 不直接访问文件、引擎或其他 Feature。组合根负责注入服务。应用包复用现有配置和结果值类型，直接引用 StorageCore 只为向调用方提供错误类型，不操作存储文件。

## 2. 计算与数据

- [NeuralEngine](NEURAL_ENGINE_DESIGN.md) 自主实现 Float 张量、顺序 MLP、手动反向传播、SGD、Adam 与 L2。Double 参考路径只在测试中。未引入加速框架。
- [同步训练](TRAINING_SYSTEM_DESIGN.md) 按批推进，负责确定性初始化、数据划分、预处理、随机流、训练与验证统计，以及模型和训练状态快照。测试分区不参与训练或建议生成。
- [ExperimentCore](EXPERIMENT_CORE_DESIGN.md) 的 ExperimentManager 在独立 actor 上组织生命周期，提供本地数据、配置、轮末检查点、暂停、取消、恢复、双实验比较与复现。进度通过 AsyncStream 推送，detail 和历史用于重建状态。训练任务在分块之间让出执行权。
- [StorageCore](STORAGE_CORE_DESIGN.md) 保存每代的 record.json、state.bin 和 manifest.json。通过同目录临时写入、校验与重命名发布，保留上一代。记录含实际历史与配置，二进制快照保存模型和优化器。代号冲突和损坏显式报告。
- [ResearchCore](RESEARCH_CORE_DESIGN.md) 只读取投影后的 ExperimentSummary，依据五类规则产生 Finding。证据、描述键、置信等级和建议键可供英文 UI 呈现。没有写回路径。只有用户确认后，外层才能创建新实验。
- [BlackBoxApplication](APPLICATION_API_DESIGN.md) 将同一个管理器注入实验、训练和分析三个服务。按需获取只读模型值，离开训练 actor 后计算图表。建议需用户确认并提交新参数，复核证据后创建新实验。

## 3. 状态与复现

ExperimentConfig 决定本地数据与 TrainingConfig。任务决定输出维数与损失。同步 Trainer 返回完整轮次指标并提供快照。管理器在提交点将 ExperimentRecord 与 TrainingSnapshot 一起保存。曲线从真实历史取得，回归不生成准确率。暂停保存已提交进度，故障恢复使用可读代。重新运行另建 ID 并验证种子、训练配置、数据身份、样本划分和初始权重指纹。

状态与快照的边界见[阶段三审查](STAGE3_AUDIT.md)。测试工程不是应用产品。Windows 独立构建、发布测试发现及中断恢复结果见[联合报告](INTEGRATION_TEST_REPORT.md)。

### 3.1 后端加固边界

普通实验列表在训练 actor 外读取轻量摘要，逐条释放存储锁，详情和训练启动负责完整校验。目录隔离需显式确认和代号匹配。快照结构检查独立于操作系统，同环境才允许精确续训，异环境重开须另建 ID。研究器只读已核验的训练类别分布、验证混淆矩阵和历史投影。详见[阶段 4.5 报告](STAGE4_5_HARDENING_REPORT.md)。

## 4. 后续 Apple 应用规划
### 4.1 Features（App target 内的五个功能目录）

| Feature | 负责 | 不负责 |
| --- | --- | --- |
| **Dashboard** | 首页概览：最近实验入口、各功能导航、空态引导 | 任何训练或分析逻辑 |
| **NetworkBuilder** | 配置表单：隐藏层 1～3、每层 4～64 神经元、激活函数、损失、优化器与训练参数、数据集与验证集比例、随机种子；即时校验；产出 `ExperimentConfig` 并交给训练或保存 | 不执行训练、不写文件、不做诊断 |
| **TrainingMonitor** | 展示运行中与已完成实验的观测结果：Loss 曲线、Accuracy 曲线、训练集 vs 验证集对比、混淆矩阵；可选的权重与激活值热力图 | 不做统计推断或建议；不修改配置；热力图是可选加分项，不阻塞 MVP |
| **ExperimentManager** | 实验列表、保存与命名、复现（用同一配置重新运行）、两个实验并排比较（配置差异 + 指标并列） | 不做诊断（诊断归 Researcher） |
| **Researcher** | 对选定实验触发分析，展示诊断、证据与建议；明确标注"仅供参考，不会自动修改参数" | 不自动改参数、不改引擎、不写回配置 |

### 4.2 App（组合根）

**负责**：应用入口（`@main`）、窗口与导航路由、依赖装配（按数据目录创建 BlackBox 并注入各 ViewModel）、全局状态（如当前选中的实验 ID）与错误呈现策略。

**不负责**：任何业务规则、计算、文件读写细节。
