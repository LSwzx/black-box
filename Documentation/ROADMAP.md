# Black Box 四周开发计划（ROADMAP）

- 版本：初始化草案，2026-12-30
- 起止：**2027-01-04（周一）～ 2027-01-31（周日）**，共 4 周。日期按"确认后立即于下周一启动"排布；若实际启动日变化，整体顺延。
- 每周节奏：**周二不排任务**（固定休息日）；周一、周三、周四、周五推进，周末留作缓冲与收尾。
- 适用范围：只覆盖 [README](../README.md) 所列 MVP 五项；每周列出的"不做"与"范围外"同样有效。

## 先看风险

1. **环境风险（阻塞第 1 周）**：主开发需要 macOS + Xcode 27，目前手头设备（iPad、Windows、iPhone）都跑不了 Xcode 27。详细检查结果与可行路径见 [ENVIRONMENT.md](ENVIRONMENT.md)。若第 1 周前不能解决 Xcode 27 的访问，第 1 周的工程搭建与 UI 相关任务无法开工；只能先在云端用 Swift 工具链推进不依赖 Xcode 的核心包逻辑。
2. **时间冲突**：1 月同期还有 Swift Student Challenge 2027 备赛（1/10 定题、1/24 demo、2/7 打包预检、2/8 开窗、截止 3/1 15:59）。本计划四周与备赛高峰完全重叠，**建议备赛节点优先**：Black Box 每周只承诺 2～3 个核心任务，赶不上就整周顺延，不挤占备赛时间。
3. **可选功能**：权重/激活热力图是 MVP 中的"可选"项，只放在第 4 周末尾，做不完直接顺延，不影响 MVP 验收。

## 范围基线

**要做（MVP）**：NeuralEngine（前向/反向、ReLU/Sigmoid/Tanh、MSE/交叉熵、SGD/Adam、L2、数值梯度检验）；NetworkBuilder（1～3 隐藏层、每层 4～64 神经元、激活与训练参数）；TrainingMonitor（Loss 曲线、Accuracy 曲线、训练/验证对比、混淆矩阵、可选热力图）；ExperimentManager（保存、复现、列表、两两并排比较）；Researcher（只读、本地规则/统计，输出诊断、证据、建议）。

**四周内不做**：CNN/RNN/Transformer 等非 MLP 结构；SGD/Adam 之外的优化器；L2 之外的正则化；Dropout；学习率调度；数据导入/自定义数据集编辑；模型导出；多用户/云同步；在线大模型；自动调参或将建议自动写回配置；除"两个实验并排比较"外的批量对比。

## 第 1 周（01-04 ～ 01-10）：工程落地 + 引擎数学地基

UI 为零，只做工程与引擎。

- [ ] 解决 Xcode 27 的访问路径（本机/借用 Mac/云 Mac，或先用 GitHub Actions 的 `xcode-27` runner）
- [ ] 建 `BlackBox.xcodeproj`（App target、Feature 测试与 App 测试 target），引用 4 个本地包
- [ ] 为 `Packages/NeuralEngine` 等 4 个包建 `Package.swift` 与 `Sources/`，空壳能编译
- [ ] 接入 GitHub Actions（`xcode-27` runner）：每次 push 跑 4 个包的 `swift test`
- [ ] NeuralEngine：网络拓扑与参数容器、确定性初始化（显式 seed）
- [ ] NeuralEngine：前向传播、反向传播
- [ ] NeuralEngine：ReLU、Sigmoid、Tanh（含导数）
- [ ] NeuralEngine：MSE、交叉熵（含 softmax 配合约定，写入 ADR）
- [ ] NeuralEngine：数值梯度检验工具（中心差分）

**出口标准**

- 4 个包 `swift build` 通过，CI 绿灯；
- 数值梯度检验对「3 种激活 × 2 种损失 × 带/不带 L2」全部通过，相对误差落在阈值内（初定 ≤ 1e-6，按首轮实测校准并记录）；
- 激活、损失、前向、反向均有单元测试。

**本周不做**：优化器、训练循环、任何 UI。

## 第 2 周（01-11 ～ 01-17）：训练闭环 + 存储

- [ ] NeuralEngine：SGD、Adam、L2 正则化，并与手算的单步更新对照测试
- [ ] 数据集：选定并内置至少一个小型离线分类数据集（含输入维度、类别数、版本号）
- [ ] ExperimentCore：`ExperimentConfig` 定义与校验（1～3 隐藏层、每层 4～64 神经元、超参范围）
- [ ] ExperimentCore：训练/验证划分、小批量训练循环、按 epoch 记录 loss 与 accuracy、混淆矩阵
- [ ] StorageCore：JSON 原子读写、列举、删除，信封带 `schemaVersion`
- [ ] ExperimentCore：实验仓库（保存/读取/列出）与 `ExperimentRecord` 编解码
- [ ] 复现性测试：同配置同 seed 重跑，指标逐项一致

**出口标准**

- 端到端测试跑通：配置 → 训练 → 落盘 → 读回 → 复跑一致；
- 内置数据集上训练到明显高于随机猜测的准确率（冒烟级即可）；
- `ExperimentRecord` 字段定稿并补一条 ADR。

**备注（待决）**：任务书没有指定数据集。MVP 的 Accuracy 与混淆矩阵依赖一个分类数据集，建议第 1 周末定选型（例如内置的二维合成分类集，或打包进 `Resources/` 的经典小型数据集子集），并记录决定理由。

**本周不做**：UI、诊断规则。

## 第 3 周（01-18 ～ 01-24）：搭得起来、看得见

- [ ] App：入口、导航骨架、依赖装配；各 Feature 先通空页
- [ ] NetworkBuilder：网络结构与训练参数表单、范围校验、产出 `ExperimentConfig`
- [ ] ExperimentCore：后台训练任务、进度上报、取消
- [ ] TrainingMonitor：Loss 曲线、Accuracy 曲线（训练 vs 验证）、混淆矩阵
- [ ] 测试：NetworkBuilder 校验与 ViewModel、TrainingMonitor 指标映射的单元测试

**出口标准**

- 从 UI 搭一个网络 → 启动训练 → 实时看到两条曲线 → 训练结束看到混淆矩阵；
- 训练期间界面可操作，可取消；
- ViewModel 单测覆盖主要状态（空态、运行中、完成、失败/取消）。

**本周不做**：ExperimentManager、Researcher 的正式功能（可留空壳与路由）。

## 第 4 周（01-25 ～ 01-31）：管理、诊断、收口

- [ ] ExperimentManager：实验列表、保存与命名、一键复现、两个实验并排比较
- [ ] ResearchCore：本地规则与统计分析（初版规则如：过拟合、欠拟合/容量不足、学习率过大、学习率过小、训练不稳定、梯度消失/爆炸、L2 过强等），输出诊断、证据、建议
- [ ] Researcher：展示诊断报告，只读，无自动应用入口
- [ ] 可选：权重与激活值热力图
- [ ] 收口：更新 README 状态、补 ADR、写 MVP 验收记录

**出口标准**

- 五个 MVP 功能都能演示，且仅限 MVP 范围；
- 在至少 3 个典型实验（正常收敛、过拟合、学习率失当）上，Researcher 的诊断与证据数值对得上；
- 全部测试通过；热力图若未完成，明确记为后续项。

## 缓冲与顺延规则

- 备赛节点（1/10、1/24、2/7、2/8）前后各留 1 天不排 Black Box 任务。
- 任一出口标准未达成，不顺延功能、不透支测试：整周顺延或砍掉可选功能，不允许跳过梯度检验或复现性测试。
- 环境问题若第 1 周内未解决：可在云端（Linux Swift 工具链 / GitHub Actions）先推进 4 个核心包的逻辑与测试，`App/` 与 `Features/` 的工程与 UI 任务整体顺延。

## 验收后的停止点

第 4 周出口达成后停下汇报，不自行开始 MVP 之外的功能。
