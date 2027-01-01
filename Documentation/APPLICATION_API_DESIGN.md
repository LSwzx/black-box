# BlackBoxApplication 调用指南

`BlackBoxApplication` 是一个本地 SwiftPM 库。界面目标只需导入该模块和 Foundation。应用启动时为每个本地可写目录创建一个 `BlackBox(root:)`，复用其三个服务。初始化同步创建目录，应在主线程外执行，非法 URL、权限或 I/O 错误会抛出。其余服务方法均使用 `async throws`。视图模型可以保存结果值，不持有训练器、仓储或可变权重。

## 一次完整的调用

`confirmed` 必须来自用户明确选择。示例通过改变 L2 和训练轮数来说明如何传入一组新参数。两项变化都出现在比较结果中，不能把差异单独归因于 L2。

```swift
import Foundation
import BlackBoxApplication

func demo(_ app: BlackBox, confirmed: Bool) async throws -> ExperimentComparison? {
    let id = try await app.experiments.openDemo()
    let record = try await app.experiments.detail(id)
    let history = try await app.training.history(id)
    let charts = try await app.analysis.inspect(id)
    let field = try await charts.boundary()
    guard let first = field.samples.first else { return nil }
    let layers = try await charts.activations(sampleIDs: [first.id])
    let weights = try await charts.weights(layer: 0)
    let report = try await app.analysis.diagnose(id)
    // 界面可分别展示 history.loss、field、layers、weights、report。
    guard confirmed, let advice = report.findings.first(where: { $0.diagnosis == .overfitting })
    else { return nil }

    let old = record.config.training
    let options = try TrainingOptions(network: old.network, optimizer: old.optimizer,
        batchSize: old.batchSize, epochs: 12, l2: 0.01, seed: old.seed, split: old.split)
    let config = try Configuration(dataset: record.config.dataset, training: options)
    let trial = try await app.analysis.apply(advice, to: id, confirmed: confirmed,
                                              name: "L2 trial", config: config)
    let events = try await app.training.events(for: trial)
    try await app.training.start(trial)
    for await event in events {
        if let metrics = event.metrics, event.kind == .epochCompleted {
            print(metrics.epoch, metrics.validation.dataLoss)
        }
    }
    let result = try await app.training.wait(trial)
    guard result.status == .completed else { return nil }
    return try await app.experiments.compare(id, trial)
}
```

`offlineApplicationDemo` 在[联合工程](../Tests/Integration/Tests/IntegrationTests/ApplicationDemo.swift)中执行这一流程。用户拒绝建议时无需调用 apply。若要自行建模，可用以下配置代替预设。

```swift
let hidden = try HiddenLayer(width: 16, activation: .tanh)
let network = try Network(task: .binaryPoints, hidden: [hidden])
let options = try TrainingOptions(network: network, optimizer: .adam(learningRate: 0.01),
                                  batchSize: 8, epochs: 30, l2: 0, seed: 42)
let config = try Configuration(dataset: .points, training: options)
let id = try await app.experiments.create(name: "First run", config: config)
```

## 接口与错误

`Preset` 是内置数据集枚举，`Configuration.demo(_:)` 创建配置，`openDemo` 导入已完成的真实实验。配置构造器同步校验隐藏层和训练参数，任务不匹配抛 `wrongTask`。以下 ID 均为 UUID。所有需要载入记录的异步方法还可能抛出 `StorageFailure.missing/corrupt/io`、解码错误、`unsupportedVersion`、`incompatibleData` 或 `ComputationFailure`。写入时旧代号会导致 `StorageFailure.conflict`，保存错误向上层传播。显示英文文案时由应用映射错误及诊断键，不直接显示原始路径或异常描述。

### experiments

| 方法与输入 | 输出及语义 | 特殊错误 |
|---|---|---|
| `list()` | 按创建时间倒序的 `[LibraryRow]`，检查逐项 issue | 根目录不可读抛错。摘要不证明模型可用 |
| `detail(id)` | `Experiment`，含配置、游标、状态、历史、失败和可续训方式 | 非活动记录需完整校验 |
| `openDemo()` | 已完成 Noisy Points 的 ID，重复打开保留用户命名 | missingResource、incomplete |
| `create(name:config:)` | 新的 ready ID | invalidName、wrongTask、参数或分区错误 |
| `update(id,config:)` | 仅当 canStart 为真时原位重建，保留 ID、来源和创建时间 | busy、invalidTransition、incompatibleEnvironment |
| `rename(id,to:)` / `delete(id)` | 成功后返回 Void，删除应由用户确认 | busy、invalidName，未知版本拒绝操作 |
| `quarantine(id,expectedRevision:confirmed:)` | 经明确确认把坏目录移出活动库，保留文件 | confirmationRequired、notDamaged、busy、conflict |
| `recoverPrevious(id,name:)` | 从可验证的上一代另存新 ID | missing、incompatibleEnvironment、busy |
| `restart(id,name:)` | 经用户选择，将暂停、中断记录或异环境草稿按原配置重开为新 ID，第 0 步，须另行启动 | invalidTransition、busy |
| `reproduce(id,name:)` | 校验已完成实验的配置、分区及初值，返回已启动的新 ID | incomplete、busy、incompatibleData |
| `compare(a,b)` | 两条已完成记录、参数差异、可比标记与可选验证损失差 | 相同 ID 或未完成抛 incomplete |

根据详情的 `canStart` 显示启动入口。遇到 `continuation == .restartOnly` 时，先让用户确认按配置新建，再对新 ID 订阅并启动，原记录保持不变。异环境记录改名或取消前会验证本机能否重建已有快照，无法验证时抛 `incompatibleEnvironment`。

### training

| 方法与输入 | 输出及语义 | 特殊错误 |
|---|---|---|
| `events(for: id)` | 为当前观察者注册 `AsyncStream<ProgressEvent>`，不启动实验 | 终态抛 invalidTransition，restartOnly 抛 incompatibleEnvironment |
| `start(id)` / `resume(id)` | 启动或精确继续，启动成功即返回 Void | busy、invalidTransition、incompatibleEnvironment |
| `pause(id)` / `cancel(id)` | 操作落盘后返回 Void | invalidTransition 或保存错误 |
| `wait(id)` | 等待当前工作任务停止，返回完整详情。暂停或取消后仍需检查 status | 后台计算或写盘失败继续抛错 |
| `history(id)` | 返回只读 `History`。以下查询均在本地同步执行 | 读取错误同 detail |
| `availableModelEpochs(id)` | 对当前和上一代分别校验，返回可精确读取的已保存轮末编号，升序去重 | 缺上一代时仅返回已有编号，损坏与不兼容会抛错 |

`history.all` 为已完成轮的训练、验证和正则化指标。`epoch(3)` 和 `epochs(in: 2...5)` 从 1 开始，闭区间，越界抛 `missingEpoch`。`curve`、`loss`、`accuracy`、`confusion` 按时间顺序提供两分区数据。空历史返回空序列，回归的准确率与混淆矩阵为 nil。训练事件不回放，详见[事件约定](TRAINING_EVENT_API_DESIGN.md)。

### analysis 与 Charts

| 方法与输入 | 输出及语义 | 特殊错误 |
|---|---|---|
| `inspect(id,savedEpoch:)` | 省略轮号时取当前只读视图，指定轮号时只取对应保存模型 | missingEpoch 表示没有该轮指标，modelUnavailable 表示有指标但没有模型 |
| `diagnose(id)` | 用现有历史生成 `Report`，未完成实验返回证据不足 | 记录读取错误 |
| `apply(finding,to:confirmed:name:config:)` | 复核当前实验确实包含该建议，用用户调整后的配置另建 ready 实验，记录 sourceID，不自动训练 | confirmationRequired、unrelatedOrInsufficient、unchangedConfiguration、invalidName |
| `charts.activations(sampleIDs:)` / `activations(input:)` | 训练样本 ID 数组或一个原始输入向量，分别返回多个或单个激活快照 | 非法样本数、ID、宽度、非有限值或层运算失败 |
| `charts.weights(layer:)` | 指定层的矩阵、偏置、统计和绝对值分布 | 层号越界 |
| `charts.boundary(resolution:)` | 正方形二分类网格与训练样本，默认 64 | 任务错误、超出 2～128 或 CancellationError |

`charts.cursor` 和 `charts.sampleIDs` 是同步只读属性。绘图计算均使用同一份快照，无需占用训练 actor。调用方应取消过期任务，并按实验 ID 和步号筛掉旧结果。坐标与矩阵约定见[可视化接口](VISUALIZATION_API_DESIGN.md)。
