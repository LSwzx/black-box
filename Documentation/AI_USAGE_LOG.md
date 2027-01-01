# Black Box 人工智能辅助开发记录

本记录由 OpenAI Codex 根据本次工作整理。负责人提供项目目标、技术约束、数学规范和验收任务。尚无人工逐项审核或独立复算记录，不把自动测试、生成代码或提交账号视为人工贡献证明。其他会话或工具的使用情况需据实补录。

| 环节 | 工具与工作范围 | 验证方式 |
|---|---|---|
| 环境 | Codex 检查 Windows、Swift、GitHub CLI，配置本机命令行和编辑器 | 仓库外临时包测试 |
| 阶段二 | Codex 起草 Documentation 下的 NEURAL_ENGINE_DESIGN、TRAINING_SYSTEM_DESIGN、TESTING_STRATEGY、API_DESIGN 四份文档 | 文档交叉检查，未运行算法 |
| 阶段三 | Codex 按任务书生成 Packages/NeuralEngine 下的清单、源文件和自动化测试并维护本记录 | 具体执行记录随阶段补充 |

## 参赛边界

根据 [Apple 2027 条款](https://developer.apple.com/swift-student-challenge/policy/) 与[资格说明](https://developer.apple.com/swift-student-challenge/eligibility/)，应完整披露 AI 辅助，参赛者须能体现重要的个人贡献和技术理解。本包仅用于内部开发。后续应用应采用英文内容、本地资源、离线预置实验，三分钟内能完成配置、训练、观察和解释。使用 Xcode 27 或 Swift Playground 4.7 及以上版本，提交合格应用 ZIP，最大 500 MB。截止时间为 2027 年 2 月 28 日 23:59 PST。应预留离线真机复测和提交时间。

人工复核待办包括独立解释损失与链式法则、复算偏置和 Adam、检查数据隔离及演示恢复过程。按实际工作补录日期、个人修改、发现的问题和验证证据。

## 阶段三执行记录（2026-12-31，Windows x86_64）

OpenAI Codex 生成了本阶段整个 NeuralEngine 包的实现及测试。生产代码范围为 EngineError、Tensor、Activation、Loss、RandomStream、Network、Backward、Optimizer、Dataset、Metrics、Trainer 和 Snapshot。另生成 Package.swift、Tests/NeuralEngineTests 下全部 13 个 Swift 测试文件，并用开发期脚本抽取 [MNIST 测试夹具](../Packages/NeuralEngine/Tests/Fixtures/README.md)。数据属于第三方，未使用现成训练框架。Codex 修改了 README、接口设计、训练与测试文档并执行命令行验证。本记录不代表负责人已完成人工审查。

| 阶段 | Windows Swift 6.4.4 自动测试结果 |
|---|---|
| 建包、张量、激活与损失 | 累计 1、4、7 项通过 |
| 前向、手动反向 | 累计 10、12 项通过 |
| 数值梯度验收 | 14 项通过后才开始优化器。18 组基础组合和 2 组深层补充，共 19,710 个参数坐标 |
| 优化器、数据划分、指标、训练 | 累计 16、17、19、23 项通过 |
| 快照、真实数字数据 | 累计 27、28 项通过 |
| 最终调试构建 | 在 Packages/NeuralEngine 运行 swift build 成功。swift test 共 32 项通过，0 项失败，测试执行 62.132 秒。更换测试资源定位方式后，旧构建目录报告 3 条过期文件警告 |

梯度误差按设计稿的量纲归一化公式计算。独立 Double 标量前向采用相对步长 1e-5，阈值 1e-4，最大误差 4.63475e-8。生产 Float 对每层首个权重及偏置用 1/512、1/256、1/128 三个步长交叉核验，阈值 5e-4，最大误差 9.71240e-5。Float 损失相减受舍入影响，因此采用较大的步长。结论只针对这些固定夹具，未作全参数范围保证。

| 固定种子 42 的本地实验 | 验收结果 |
|---|---|
| 二维点，50 轮 | 验证集交叉熵 1.0155786 → 0.0022485352，12 个验证样本准确率 100% |
| 正弦，200 轮 | 验证 MSE 0.36104235 → 0.00647158，MAE 0.059752446。200 轮是设计稿中的回归压力测试，不作为演示默认轮数 |
| MNIST 子集，30 轮 | 训练集交叉熵 2.2842152 → 0.0071031954，验证准确率 85%（51/60）。100 个测试样本独立留出 |

完整快照测试覆盖 SGD、Adam、首批前、轮中、评估分块和轮边界。JSON 往返后对照继续训练的首步与最终快照。另测未知版本、字段缺失、游标与数据不匹配、重复排列和数值失败时不提交更新。验证范围限同机、同数据、同工具链。未验证跨设备逐位一致性、应用层断电写盘、最终三分钟体验或参赛资格。

## Windows 发布构建补充验收

默认构建器执行 `swift test -c release` 曾以退出码 0 结束但发现 0 项测试，不能计为通过。单独增加链接选项也未解决。在全新构建目录使用以下命令，确认 SwiftPM 原生构建系统无需额外链接参数即可运行完整测试。

```powershell
swift test -c release --build-system native --scratch-path D:\SwiftDev\BlackBoxNativeClean02
```

在 Packages/NeuralEngine 目录实测 32 项通过、0 项失败，执行用时 0.484 秒，不含编译。三组训练结果与调试构建一致。默认发布构建器漏发现测试的底层原因未确认，验收需同时检查退出状态与测试计数。以上是 Windows 测试耗时，不代表 Apple 设备体验。

干净发布构建另有 WinSDK 的 wchar_t 模块归属警告，编译器自动恢复，未出现项目源码编译错误。
## 阶段四辅助记录

OpenAI Codex 在负责人给定需求与阶段三源码基础上完成本阶段代码、测试、诊断实验和文档。以下均为 AI 辅助生成或修改的范围。

- 审查 NeuralEngine 的计算、恢复、控制和划分，检查 SwiftPM 生成的运行器、DLL 导入表与测试锚点。修改测试目标清单、Snapshot.swift，新增 AuditTests.swift。阶段三的 Windows 发布模式零测试问题已有针对性修正，详见[审查报告](STAGE3_AUDIT.md)。
- 编写 StorageCore、ExperimentCore、ExperimentRecords 目标与 ResearchCore 的清单、生产代码和测试。实现分代发布、校验与恢复、异步训练控制、列表与比较、只读诊断规则和证据。规则阈值由 Codex 选择，未由人工或统计研究验证。
- 复用阶段三已抽取的本地 MNIST 数据，复制到实验包资源目录。Codex 用真实训练命令生成 60 轮 Noisy Points 示例及快照，未手工拟造损失或诊断。新增 Tests/Integration 测试工程和独立进程探针。
- 更新架构、计划、使用记录、根说明、Git 属性与忽略项，新增阶段三审查、三个模块设计和联合测试报告。自动化构建和测试结果见[联合验收](INTEGRATION_TEST_REPORT.md)。

负责人在上阶段推送前表示已检查。其具体检查范围未记录。本阶段暂无人工逐项复核或本人独立复算记录。自动化输出不代替个人技术理解。建议本人记录对快照边界、数据隔离、规则证据和实际交互的复核与独立改动。

## 2027-01-01　阶段 4.5 后端加固

OpenAI Codex 根据负责人给定的[全仓审计](audit/FULL_REPOSITORY_AUDIT.md)修改了存储扫描、隔离、元数据读取、引擎分区与快照验证、实验管理与记录、诊断规则及中断探针。生成了损坏记录、异环境、类别频数、稠密梯度、失败记录、性能和诊断规则的回归测试，更新设计和验收文档。

Codex 在仓库外的两份本地副本中加入计数打印，运行同一 Release 基准。正常测试不依赖这些副本。结果见[加固报告](STAGE4_5_HARDENING_REPORT.md)。本轮未收到人工复核结果，未记录人工实现、独立解释或 Apple 设备验收。

## 2027-01-01　阶段 4.6 后端封板

负责人提供功能范围、平台约束和验收要求。OpenAI Codex 检查四包源代码并编写了以下内容。

- 在 NeuralEngine 的 `Visualization.swift` 中复用前向、预处理与稳定 Sigmoid。新增激活、权重统计、预测网格和相应真实样本测试。
- 扩展 ExperimentCore 的管理器、仓储初始化与错误类型，新增只读模型视图、轮次查询、事件广播及控制、历史、权限测试。Codex 选择每次 32 个激活样本、每个网格批次 256 点、进度约 100 毫秒节流及权重绝对值分桶。
- 编写本地 BlackBoxApplication 包与四项调用测试，更新联合工程、真实演示用例、README 和设计及验收文档。沿用打包的完成记录，未生成替代训练指标。首次 Debug 演示断言漏掉运行环境差异，已按实际记录分别验证同环境和异环境的完整差异集合。
- 自动化测试和限制联网条件见[封板报告](BACKEND_FINALIZATION_REPORT.md)。本轮没有收到负责人对新增代码的人工复核或个人算法解释记录。没有创建界面、Apple 工程或提交参赛材料。

## 2027-01-01　Windows 收尾审查修复

负责人指定修复 H-01 与 M-01～M-04，要求重点验证 M-02，并保留本地改动等待复核。OpenAI Codex 复核了快照随机流、分代存储、训练事件、草稿启动和样本访问路径，修改 NeuralEngine、ExperimentCore、六份包清单、相关测试与文档。采用训练分区作为唯一绘图和按 ID 分析的样本来源，收回应用入口对原始数据加载方法的访问权限。

Codex 添加 Swift 回归用例、SwiftPM 部署版本检查脚本并在仓库外运行故障探针与调用方编译检查。实测结果见[收尾报告](audit/WINDOWS_FINAL_REVIEW.md)。未收到负责人对本批代码的人工验收结果，未使用 Apple 设备或开发界面。
