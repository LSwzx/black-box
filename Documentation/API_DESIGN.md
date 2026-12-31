# Swift 接口与模块边界

阶段三已对照 NeuralEngine 实现修订。第四阶段已实现的外层服务以 [实验管理](EXPERIMENT_CORE_DESIGN.md)、[存储](STORAGE_CORE_DESIGN.md) 和 [诊断](RESEARCH_CORE_DESIGN.md) 为准。下文的 Swift 声明省略函数体、部分初始化器和访问修饰符，仅用于说明签名，不构成可编译源码。计算遵循[引擎设计](NEURAL_ENGINE_DESIGN.md)，提交点遵循[训练系统](TRAINING_SYSTEM_DESIGN.md)，验收见[测试策略](TESTING_STRATEGY.md)。

## 1. 模块依赖

箭头表示编译期依赖。四个本地 Swift 包均可在 Windows 开发和测试。App、Features 与 Apple 适配在核心通过验收后接入。

```text
App（组合根） → Features（SwiftUI + MVVM）
App → 四个包的公开入口
Dashboard / NetworkBuilder / TrainingMonitor / ExperimentManager → ExperimentCore
Researcher → ResearchCore、ExperimentCore 的只读记录
ResearchCore → ExperimentCore 中的 ExperimentRecords 目标
ExperimentCore 主目标 → ExperimentRecords、NeuralEngine、StorageCore
ExperimentRecords、NeuralEngine、StorageCore → 无项目内依赖
```

在 ExperimentCore 包内将只读数据投影单独做成 `ExperimentRecords` 目标及同名库产品，避免只靠约定限制 ResearchCore 对训练服务的访问。仍为四个包。记录目标只含基础值、数组和枚举，不引用引擎类型。主目标持有完整 `ExperimentRecord`，显式映射为 `ExperimentSummary`。ResearchCore 仅声明该记录产品依赖。不要从记录目标重新导出主目标。

数据流为用户配置 → `ExperimentConfig` 校验 → `TrainingConfig` 与 `Dataset` → `Trainer` → `TrainingEvent` → 完整记录 → 存储或只读摘要。Feature 不持有网络、可写张量或文件路径。App 只装配服务。外层控制异步任务，内层训练同步推进，解决[旧架构](ARCHITECTURE.md)中训练职责与本阶段要求的差异。

## 2. NeuralEngine 的类型与可见性

`struct` 表示有明确所有者的值，数组使用写时复制。`enum` 限定合法选择，避免输出类型与损失任意搭配。公开配置和快照为不可变值，状态更新通过 `mutating` 方法集中执行。Trainer 由外层单一任务独占，禁止复制出多个并行写入者。跨任务值遵守 `Sendable`，持久化值遵守 `Codable` 并在解码后重新验证。首版无需层协议、张量协议、优化器类层次或计算图。

### 2.1 张量和数据

```swift
public enum Shape: Equatable, Codable, Sendable {
    case vector(Int)
    case matrix(rows: Int, columns: Int)
}

public struct Tensor: Sendable, Codable {
    public let shape: Shape
    private(set) var values: ContiguousArray<Float>
    public init(shape: Shape, values: [Float]) throws
    public func value(at index: Int) throws -> Float
    public func value(row: Int, column: Int) throws -> Float
    public mutating func set(_ value: Float, at index: Int) throws
    public mutating func set(_ value: Float, row: Int, column: Int) throws
    public func matmul(_ rhs: Tensor) throws -> Tensor
    public func transposed() throws -> Tensor
    public func adding(_ rhs: Tensor) throws -> Tensor
    public func subtracting(_ rhs: Tensor) throws -> Tensor
    public func multiplyingElements(by rhs: Tensor) throws -> Tensor
    public func adding(_ scalar: Float) throws -> Tensor
    public func subtracting(_ scalar: Float) throws -> Tensor
    public func scaled(by scalar: Float) throws -> Tensor
    public func divided(by scalar: Float) throws -> Tensor
    func addingBias(_ bias: Tensor) throws -> Tensor
    func sumRows() throws -> Tensor
}

public enum LearningTask: String, Codable, Sendable {
    case binaryPoints, mnist, sine
}
public enum Targets: Sendable {
    case classes([Int])
    case regression(Tensor)
}
public struct Dataset: Sendable {
    public let identity: DatasetIdentity
    public let ids: [Int]
    public let features: Tensor
    public let targets: Targets
    public let reservedTestIDs: [Int]
    public let generationState: UInt64?
}
```

`DatasetIdentity` 包含数据集标识、版本、内容校验值。数据总行数为 N 时，ID、特征行与目标一一对应。官方测试来源通过保留 ID 指定，其他数据可留空。`Batch` 是按同一排列取出的局部特征与目标，ID 保留在当前排列中。`Tensor` 自定义编码形状与逐元素位模式，解码时重新走维度及有限性检查，不暴露底层可写缓冲区。

### 2.2 计算与优化

```swift
public enum Activation: String, Codable, Sendable {
    case relu, sigmoid, tanh, linear
    func apply(_ z: Tensor) throws -> Tensor
    func backward(upstream: Tensor, z: Tensor, output: Tensor) throws -> Tensor
}

enum LossFunction {
    case mse, binaryLogits, multiclassLogits
    init(task: LearningTask)
    func value(output: Tensor, targets: Targets) throws -> Float
    func valueAndGradient(output: Tensor, targets: Targets) throws
        -> (dataLoss: Float, gradient: Tensor)
}

struct Layer {
    var parameters: LayerParameters
    let activation: Activation
    func forward(_ input: Tensor) throws -> (z: Tensor, output: Tensor)
    func backward(input: Tensor, delta: Tensor) throws
        -> (gradient: LayerGradient, inputGradient: Tensor)
}

struct NeuralNetwork {
    private(set) var layers: [Layer]
    let config: NetworkConfig
    func predict(_ features: Tensor) throws -> Tensor
    func lossAndGradients(_ batch: Batch, l2: Float) throws -> BatchResult
    init(config: NetworkConfig, parameters: [LayerParameters]) throws
}

public enum OptimizerConfig: Codable, Sendable {
    case sgd(learningRate: Float)
    case adam(learningRate: Float, beta1: Float, beta2: Float, epsilon: Float)
}
public enum OptimizerState: Codable, Sendable {
    case sgd
    case adam(step: UInt64, first: [LayerParameters], second: [LayerParameters])
}
struct Optimizer {
    let config: OptimizerConfig
    let state: OptimizerState
    func proposedUpdate(parameters: [LayerParameters], gradients: [LayerGradient])
        throws -> (parameters: [LayerParameters], state: OptimizerState)
    init(config: OptimizerConfig, parameters: [LayerParameters], restoring: OptimizerState? = nil, step: UInt64 = 0) throws
}
```

- `LayerParameters` 和 `LayerGradient` 各有 `weight`、`bias` 两个 Tensor，分开命名防止误传。Adam 的两个数组用参数同形容器，结构与层序固定。新建时根据配置构造无状态 SGD 或全零 Adam 状态。
- `predict` 返回原始分数或回归值。`Layer.backward` 接收已乘激活导数的 δ，返回数据梯度和输入梯度。`NeuralNetwork` 负责在层间调用 `Activation.backward`，仅为 W 加一次 L2。`BatchResult` 含 `dataLoss`、`regularizationLoss`、`gradients`，总损失为前两者之和。
- `proposedUpdate` 不修改旧状态。Trainer 校验候选参数、候选优化器及新游标后一次提交。训练之外用 `ModelSnapshot` 构造只读预测路径，避免暴露内部 Layer。上述内部类型由包内测试访问。

### 2.3 训练、评估与快照

```swift
public struct HiddenLayerConfig: Sendable, Codable {
    public let width: Int
    public let activation: Activation
}
public struct NetworkConfig: Sendable, Codable {
    public let task: LearningTask
    public let hidden: [HiddenLayerConfig]
}
public struct TrainingConfig: Sendable, Codable {
    public let network: NetworkConfig
    public let optimizer: OptimizerConfig
    public let batchSize: Int
    public let epochs: Int
    public let l2: Float
    public let seed: UInt64
    public let split: SplitPolicy
}

public enum TaskMetrics: Sendable, Codable {
    case classification(accuracy: Float, confusion: [[Int]])
    case regression(mae: Float)
}
public struct SplitMetrics: Sendable, Codable {
    public let count: Int
    public let dataLoss: Float
    public let taskMetrics: TaskMetrics
}
public struct TrainingMetrics: Sendable, Codable {
    public let epoch: Int
    public let step: UInt64
    public let training: SplitMetrics
    public let validation: SplitMetrics
    public let regularizationLoss: Float
}
struct Metrics {
    mutating func accumulate(output: Tensor, targets: Targets) throws
    func finish() throws -> SplitMetrics
}

public struct ModelSnapshot: Sendable, Codable {
    public let version: Int
    public let network: NetworkConfig
    public let parameters: [LayerParameters]
    public let preprocessing: Preprocessing
    public func predict(_ rawFeatures: Tensor) throws -> Tensor
}
public enum TrainingPhase: String, Sendable, Codable {
    case training, evaluating, completed
}
public struct TrainingCursor: Sendable, Codable {
    public let phase: TrainingPhase
    public let epoch: Int
    public let nextOffset: Int
    public let step: UInt64
}
public struct TrainingSnapshot: Sendable, Codable {
    public let version: Int
    public let config: TrainingConfig
    public let model: ModelSnapshot
    public let optimizer: OptimizerState
    public let cursor: TrainingCursor
    public let dataset: DatasetIdentity
    public let partitions: Partitions
    public let permutation: [Int]
    public let random: RandomState
    public let history: [TrainingMetrics]
}

public enum TrainingEvent: Sendable {
    case batchCommitted(TrainingCursor)
    case evaluationProgress(processed: Int, total: Int)
    case epochCompleted(TrainingMetrics)
}
public struct Trainer {
    public internal(set) var cursor: TrainingCursor
    public internal(set) var history: [TrainingMetrics]
    public private(set) var control: TrainingControl
    public mutating func pause() throws
    public mutating func resume() throws
    public mutating func cancel() throws
    public init(config: TrainingConfig, dataset: Dataset) throws
    public init(restoring snapshot: TrainingSnapshot, dataset: Dataset) throws
    public mutating func advance() throws -> TrainingEvent
    public func modelSnapshot() -> ModelSnapshot
    public func trainingSnapshot() -> TrainingSnapshot
    public func evaluateTest() throws -> SplitMetrics
}
```

`NetworkConfig` 根据任务推导输入宽度、输出宽度、Linear 输出和损失。隐藏层拒绝 Linear。配置与数据类型需要显式公开的校验初始化器，不依赖结构体默认成员初始化器跨包可见。`SplitPolicy` 固定划分比例及规则版本，`Partitions` 保存三组样本 ID，`Preprocessing` 保存变换种类与统计量，`RandomState` 保存算法版本与四个 UInt64 流状态。若数据由外层生成，由外层传递生成后的流状态作为 Dataset 元数据，固定资源使用未消费的生成流。

`Metrics` 按任务初始化，每个分区使用独立实例。`evaluationProgress` 的总数为训练与验证样本数之和。最后一块评估产生 `epochCompleted`，该事件发出前游标已指向新轮或 `completed`。完成后调用 `advance` 抛出状态错误。`evaluateTest` 仅在完成后由外层确认最终选择时调用，不改变历史。`ModelSnapshot.predict` 先做一次已保存的预处理，返回与网络相同的原始输出。

### 2.4 外层调用示意

```swift
var trainer = try Trainer(config: config, dataset: dataset)
let event = try trainer.advance()
let checkpoint = trainer.trainingSnapshot()
var resumed = try Trainer(restoring: checkpoint, dataset: dataset)
let nextEvent = try resumed.advance()
```

该示例只展示两次连续推进的关系。实际恢复先由实验仓库验证完整记录与数据身份。外层完成所有权转移后释放旧 Trainer，禁止继续推进旧实例。引擎不提供从 `ModelSnapshot` 单独恢复的初始化器。

数据生成与训练共用 NeuralEngine 公开的固定版本随机数值类型 `RandomStream`。外层通过 `RandomStream.generation(seed:)` 取得第一条流，生成结束将其状态写入 `Dataset.generationState`。Trainer 只从主种子派生其余三条初始流，并把收到的生成流状态纳入快照。恢复时先用临时流重建划分并复核排列，再装入快照四条流，不额外消费恢复后的随机数。

## 3. 实验服务与只读诊断（早期接口草案）

> 阶段四将服务收敛为 ExperimentManager actor，采用 UUID 和 detail 查询进度，保留同步 Trainer。下列协议与进度流为历史提案，未额外实现第二套接口。

仅在需要隔离存储、后台会话与界面测试的地方定义协议。以下协议属于 ExperimentCore，传递外层记录值，不向界面提供可写引擎入口。

```swift
public protocol ExperimentRepository: Sendable {
    func save(_ record: ExperimentRecord) async throws
    func load(id: String) async throws -> ExperimentRecord
    func list() async throws -> [ExperimentSummary]
}

public protocol TrainingService: Sendable {
    func start(_ config: ExperimentConfig) async throws -> String
    func progress(id: String) async throws -> AsyncStream<ExperimentProgress>
    func pause(id: String) async throws
    func resume(id: String) async throws
    func cancel(id: String) async throws
}
```

- `ExperimentConfig` 包含 `TrainingConfig`、数据集来源、版本、子集或生成参数。`ExperimentRecord` 保存运行状态、配置、快照及结果。`ExperimentRepository` 的具体实现调用 StorageCore 的通用 JSON 读写、列举和替换操作。StorageCore 不需要知道引擎类型。
- 服务用一个串行所有者管理每个会话的请求，后台任务按批检查暂停标志和取消信号，不能在同一隔离域中长时间无挂起地循环。`pause` 等保存成功才返回，`resume` 校验记录后恢复，`cancel` 终止后关闭进度流。流向订阅者重放最新状态，进度可合并，最终状态和失败原因可查询。完整轮次历史另存，不能靠流重建。
- `ExperimentSummary` 只含 ID、状态、任务、必要配置值、数据标识、类频数、逐轮指标和混淆矩阵等只读投影。`ResearchCore` 的 `analyze(_:) → DiagnosisReport` 只接受摘要。每条 `Finding` 包含诊断、证据和建议。过拟合引用训练下降与验证上升的区间，学习率可能过大引用当前学习率与震荡幅度，长期停滞引用窗口内损失改善量，类别不平衡引用训练类频数。回归不应用类别规则。信息不足时明确说明，不能把相关性断言为成因。
- 只有用户确认并在实验管理流程中创建新配置后才能启动新实验。诊断接口不接收训练器、仓库、写入闭包或控制服务。

## 4. 错误与平台边界

| 位置 | 错误分类与处理 |
|---|---|
| Tensor、网络 | `EngineError` 区分非法形状、越界、形状不符、标签不符和非有限数，附操作、期望与实际值。使用 `throws`，禁止对外部数据强制解包 |
| Trainer | 配置非法、阶段非法、快照不一致、步号溢出均拒绝推进。数值失败附层号、轮号与偏移，保留最近提交点 |
| StorageCore | `StorageError` 区分文件不存在、版本不支持、损坏与写入失败，保留旧记录 |
| ExperimentCore | `ExperimentError` 映射数据不匹配、保存失败、非法控制请求与底层错误。取消是单独状态，不能报告训练成功 |

Windows 核心只使用 Swift 标准库、跨平台 Foundation 和包内 Swift Testing。先用微型用例验证 Float 的 `exp`、`log`、`log1p`、`tanh`、幂运算及 JSON 位模式往返。如某个数学重载不可用，在包内单一数学文件封装对应平台 C 运行库的单精度函数，保持公式一致。文件路径由调用方传入，用文件 URL 拼接。不能假设 Windows 文件替换与 Apple 平台行为相同，按训练文档的故障恢复规则验证。

Windows 核心包的实际构建记录见 [AI 使用记录](AI_USAGE_LOG.md)。若 SwiftPM 默认构建出现锁冲突，先等待同目录构建退出，再使用独立 `--scratch-path`。本机可用 `swift test --build-system native` 做对照。无需 Xcode、SwiftUI、CoreML 或第三方训练框架。

Mac 阶段才由 SwiftUI 的主 Actor 视图模型消费节流事件。可选 Accelerate 仅在 Apple 适配文件替换矩阵乘法等底层算子，保留纯 Swift 路径和相同形状、错误、梯度及测试契约。Windows 阶段不创建适配文件或链接 Apple 框架。

## 5. 阶段三修订说明

- 旧优化器恢复签名缺少网络形状与已提交步数，无法验证矩和步号。新签名同时接收参数及步数。网络按候选参数构造新值，验证后整体替换，以免逐层写入造成部分更新。
- 固定资源不涉及生成随机数，Dataset 的 generationState 可为空，此时使用种子派生的初始状态。数据校验按输入行序计算，续训需保持原始行序。模型输入只接受未标准化的原始特征。
- 当前没有 ExperimentCore，Trainer 提供同步暂停、继续与取消入口，调用者在两次推进之间控制。恢复新实例默认可运行，控制状态不进入快照。稍后由实验服务保存取消标记、调度和持久化，禁止用已取消记录自动续训。
- Windows 默认构建器在复制测试资源时曾在包根遗留重复文件，测试改用源文件相对路径定位 Tests/Fixtures。库产品无资源和网络依赖。
