# 阶段 4.6 后端封板报告

## 开发前检查

2027-01-01 在 Windows 11 上检查 `main` 的 `84a295c`，工作区干净，Swift 6.4.4、x86_64。以下结论来自源码，未将上阶段成绩作为本次运行结果。

| 检查点 | 已具备的能力与本阶段缺口 |
|---|---|
| 前向中间量 | `NeuralNetwork.forwardForTraining` 临时返回各层输入、激活和线性输出。按需在只读模型上复用，无需在训练中持久化。 |
| 权重与偏置 | `ModelSnapshot.parameters` 含逐层 Tensor，缺面向绘图的行列、数值和分布。 |
| 历史 | `ExperimentRecord.history` 保存已完成轮的双分区指标，`summary.curve` 已有损失和可选准确率。缺区间查询及可用模型位置说明。 |
| 训练器 | `Trainer` 暴露控制状态、游标、分区和历史，`advance` 返回批次、评估分块和轮末事件。 |
| 实验进度 | `ExperimentManager.detail` 可轮询活动会话，缺多订阅异步流及实时模型读取。 |
| 持久化 | `FileStore.load` 可读取当前和上一代，仓储负责校验。每代含历史，不能据此声称每轮都有独立模型。 |
| 诊断 | `Researcher.analyze` 已返回证据、置信程度和建议键。沿用只读接口，在应用层组织确认与新建。 |

新增本地应用包作为调用入口，保留原四包的依赖方向。

## 交付范围与验收依据

| 能力 | 入口与验证 |
|---|---|
| 激活与权重 | [可视化接口](VISUALIZATION_API_DESIGN.md) 使用真实前向和模型参数。逐层对照原引擎输出、统计、矩阵方向、偏置和分桶。非有限输入抛错。对比调用前后快照及活动实验的重跑历史。 |
| 二维边界 | 已训练 Points 与随包 Noisy Points 都与直接推理对照。验证 17、19、64、128 等分辨率、256 点批次交界、标签和原始范围，拒绝超限及非二分类任务。 |
| 实时事件 | [训练事件](TRAINING_EVENT_API_DESIGN.md) 包含全部九类。慢订阅者收到相同事件，轮末指标与重开后持久化结果一致。测试覆盖取消观察、暂停、继续、取消实验和数值失败。 |
| 历史与模型 | 全部、指定轮、闭区间、双分区损失、分类准确率和混淆矩阵可读。模拟第 30 轮后改名使第 29 轮模型被轮换，仍能查询该轮指标。回归无分类曲线。 |
| 应用接口 | [应用层指南](APPLICATION_API_DESIGN.md) 按实验、训练、分析拆分调用。仅导入应用包检查配置编辑、建议确认、错误传播、恢复、复现、比较和删除。 |
| 本地演示 | [联合用例](../Tests/Integration/Tests/IntegrationTests/ApplicationDemo.swift) 导入 60 轮预设，读取真实曲线、网格、激活与权重，检查本地规则给出的过拟合证据。模拟用户确认 L2 为 0.01、训练 12 轮，单独启动并比较两份记录。 |

### 复跑方法

在仓库根目录运行下列命令。每个工程都会编译对应目标并运行测试，验收时额外核对实际发现数与测试名称。

```powershell
$paths = @("Packages/NeuralEngine", "Packages/StorageCore", "Packages/ExperimentCore",
           "Packages/ResearchCore", "Packages/BlackBoxApplication", "Tests/Integration")
foreach ($mode in @("debug", "release")) {
    foreach ($path in $paths) {
        swift test -c $mode --package-path $path --disable-automatic-resolution
        if ($LASTEXITCODE -ne 0) { throw "$path $mode" }
    }
}
```

另对应用包单独执行两种配置的 `swift build`。独立计时可用 `swift test -c release --package-path Tests/Integration --disable-automatic-resolution --filter offlineApplicationDemo`。跨进程探针使用同一空临时目录依次执行 `InterruptionProbe interrupt` 与 `InterruptionProbe resume`。

## Windows 验收结果

所有工程在 Debug 与 Release 均成功编译。应用包另行构建成功。两种模式测试名逐一配对，原 73 项保留，新增 16 项，每种模式均为 **89 项通过，0 项失败**。表中为测试秒数，不包含编译，跨模式不重复累计。

| 工程 | 新增 | Debug 通过 / 秒 | Release 通过 / 秒 |
|---|---:|---:|---:|
| NeuralEngine | 3 | 38 / 45.091 | 38 / 1.011 |
| StorageCore | 0 | 4 / 0.223 | 4 / 0.215 |
| ExperimentCore | 8 | 29 / 19.029 | 29 / 18.169 |
| ResearchCore | 0 | 9 / 0.009 | 9 / 0.002 |
| BlackBoxApplication | 4 | 4 / 1.210 | 4 / 1.279 |
| Tests/Integration | 1 | 5 / 29.735 | 5 / 15.738 |

首次 Debug 联合运行中，新增的 `offlineApplicationDemo` 对比断言失败。内置预设由 Release 生成，调试模式重跑时额外报告了运行环境差异。修订测试以真实环境是否相同分别断言完整差异集合，未过滤掉其他差异，未改比较实现。两种模式各重新跑满 5 项并通过。部分构建出现 WinSDK 的 wchar_t 导入上下文警告，编译器自动恢复。

在最终联合验证进程中将 HTTP、HTTPS、ALL 代理设置为不可用的本机端口，清空 NO_PROXY，限制 Git 仅用 file 协议。所有依赖均为本地路径，运行时未引入网络接口。独立进程中断探针在第 1 轮后按预期以 73 退出，第二进程续训到 30 轮并与从头训练的完整快照逐值相等，退出 0。

完整演示在并行测试中耗时 Debug 5.230 秒、Release 4.570 秒，单独运行 Release 测得 **1.786 秒**。两次实验的验证数据损失之差（新减旧）为 -0.17906463。调整同时改变 L2 和训练轮数，不能把改善单独归因于 L2。演示和中断探针的额外运行不计入 89 项。

## 封板边界

- 以上时间仅覆盖本机后端，未含界面绘制、阅读、用户决策和 Apple 设备运行时间。尚不能据此认定三分钟整体验收已完成。
- 未关闭物理网卡，代理限制不等于系统级隔离。未实测 Apple 资源打包、跨设备迁移或断电写入。
- 模型只按现有分代策略保留。事件不承担持久化，不支持回放。无丢弃队列需要调用方及时消费或取消。应用层诊断确认取决于未来界面的明确用户操作。
- 本阶段停止扩展后端。未创建 SwiftUI、Xcode App 或正式版本标签。

## 逐项测试记录

从本轮最终 Swift Testing 通过行提取测试名与耗时。下表每行在两种模式都通过。时间单位为秒，不含编译。并行运行的单项耗时不能直接相加。参数化测试按 Swift Testing 发现的函数数统计。

### NeuralEngine

| 测试 | Debug | Release |
|---|---:|---:|
| `activations()` | 0.084 | 0.007 |
| `adamTwoSteps()` | 0.084 | 0.007 |
| `batchAndPenalty()` | 0.084 | 0.007 |
| `binaryTraining()` | 0.665 | 0.012 |
| `confusionOrientation()` | 0.077 | 0.007 |
| `controlsAndTail()` | 0.084 | 0.007 |
| `deepGradients()` | 0.084 | 0.009 |
| `denseTenClassGradient()` | 0.167 | 0.008 |
| `elementMath()` | 0.084 | 0.007 |
| `failedUpdateIsAtomic()` | 0.084 | 0.007 |
| `gradientMatrix(_:)（3 组参数）` | 3.393 | 0.108 |
| `handBackward()` | 0.084 | 0.007 |
| `handForward()` | 0.082 | 0.007 |
| `identicalSeeds()` | 0.302 | 0.007 |
| `inspectActualLayers()` | 0.320 | 0.008 |
| `invalidCheckpoint()` | 0.084 | 0.037 |
| `invalidTensor()` | 0.084 | 0.008 |
| `invalidVisualizationInputs()` | 0.084 | 0.007 |
| `lastBatchAndLargeBatch()` | 0.084 | 0.007 |
| `matrixMath()` | 0.084 | 0.007 |
| `modelRoundTrip()` | 0.201 | 0.015 |
| `mseAndBinary()` | 0.084 | 0.007 |
| `offlineDigits()` | 45.090 | 1.008 |
| `partitionAndNormalization()` | 0.084 | 0.007 |
| `penaltyEntersAdamMoments()` | 0.084 | 0.007 |
| `pointsGridMatchesRawPrediction()` | 0.877 | 0.015 |
| `rejectChangedInitialParameters()` | 0.084 | 0.007 |
| `rejectInvalidInputs()` | 0.084 | 0.007 |
| `rejectWrongClassCounts()` | 0.084 | 0.007 |
| `rejectsNonFinite()` | 0.084 | 0.007 |
| `reproducibleInitialization()` | 0.089 | 0.007 |
| `resumeAtBoundaries()` | 0.549 | 0.077 |
| `sgdAndOverflow()` | 0.084 | 0.007 |
| `sineTraining()` | 2.996 | 0.065 |
| `stableMulticlass()` | 0.084 | 0.007 |
| `syntheticTenClasses()` | 1.406 | 0.023 |
| `topologyValidation()` | 0.085 | 0.008 |
| `weightedLossAndMAE()` | 0.084 | 0.007 |

### StorageCore

| 测试 | Debug | Release |
|---|---:|---:|
| `corruptionAndRecovery()` | 0.218 | 0.212 |
| `interruptedAndFailedWrites()` | 0.206 | 0.201 |
| `localOnly()` | 0.003 | 0.004 |
| `roundTripAndRevision()` | 0.222 | 0.214 |

### ExperimentCore

| 测试 | Debug | Release |
|---|---:|---:|
| `cancellingListenerLeavesExperimentRunning()` | 14.337 | 14.173 |
| `compareDifferentTasks()` | 18.913 | 18.091 |
| `configurationEditsAreLimitedToDrafts()` | 15.127 | 15.071 |
| `controlSafety()` | 3.067 | 3.007 |
| `countsMustMatchTrainingPartition()` | 4.883 | 4.067 |
| `damagedItemIsolated()` | 2.997 | 2.568 |
| `damagedRevisionRequiresConsent()` | 5.752 | 7.680 |
| `emptyThenFullHistoryAndRetainedModels()` | 16.426 | 15.815 |
| `failedSavePropagates()` | 1.809 | 2.218 |
| `failureDetailsSurviveReopeningAndLegacyDecoding()` | 3.336 | 4.247 |
| `fixedTestSetHasNoFraction()` | 1.805 | 2.218 |
| `foreignPauseRequiresNewIdentity()` | 15.705 | 15.412 |
| `interruptionAtCommittedBatch()` | 14.473 | 14.080 |
| `lifecycle()` | 19.026 | 18.165 |
| `liveInspectionUsesCommittedBatch()` | 18.808 | 18.038 |
| `localCatalog()` | 1.805 | 2.217 |
| `malformedForeignSnapshotsRejected()` | 12.958 | 13.807 |
| `maxSeed()` | 1.804 | 2.928 |
| `noisyBoundaryIsReadOnly()` | 3.903 | 2.219 |
| `numericalFailureIsPersisted()` | 2.440 | 3.862 |
| `numericalFailureTerminatesEvents()` | 2.577 | 3.166 |
| `optimizerAndRateAreIndependent()` | 15.329 | 15.276 |
| `orderedMulticastAndDurableEpochs()` | 6.303 | 6.592 |
| `pauseResumeAndCancelEvents()` | 3.824 | 4.723 |
| `recordAndStateRoundTrip()` | 1.805 | 2.219 |
| `slowListDoesNotOwnTrainingActor()` | 10.852 | 10.242 |
| `tenDigitSummariesAvoidRestoration()` | 18.975 | 18.118 |
| `unknownModelCannotDisplaceBackup()` | 10.669 | 12.423 |
| `uuidFileAndSingleDamagedGeneration()` | 5.543 | 4.606 |

### ResearchCore

| 测试 | Debug | Release |
|---|---:|---:|
| `distributionAndDirection()` | 0.006 | 0.001 |
| `generalizationGap()` | 0.006 | 0.001 |
| `insufficientCountsDoNotConfirmImbalance()` | 0.006 | 0.001 |
| `insufficientEvidence()` | 0.006 | 0.001 |
| `malformedMatrix()` | 0.001 | 0.001 |
| `noFalseAlarm()` | 0.001 | 0.001 |
| `oscillationAndGrowth()` | 0.006 | 0.001 |
| `smallNoiseIsNotOscillation()` | 0.006 | 0.001 |
| `stalledAndRegression()` | 0.006 | 0.001 |

### BlackBoxApplication

| 测试 | Debug | Release |
|---|---:|---:|
| `adviceRequiresConfirmedEvidence()` | 1.149 | 1.024 |
| `controlAndErrorPropagation()` | 0.807 | 0.932 |
| `draftAndTrainingThroughSingleImport()` | 1.206 | 1.278 |
| `libraryRecoveryThroughApplication()` | 0.773 | 0.548 |

### Integration

| 测试 | Debug | Release |
|---|---:|---:|
| `bundledExperiment()` | 1.165 | 1.650 |
| `corruptAndRestore()` | 2.558 | 4.460 |
| `fullWorkflow()` | 29.734 | 15.737 |
| `offlineApplicationDemo()` | 5.238 | 4.586 |
| `pausedReload()` | 2.481 | 4.197 |
