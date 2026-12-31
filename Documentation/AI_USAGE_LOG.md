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
