# 可视化数据接口

`ExperimentManager.inspect(_:)` 在活动会话的已提交批次取模型值和游标，其他实验从验证通过的快照读取。`ModelInspection` 是只读值。可用相同视图生成一组时间一致的图表，训练继续后旧视图不变。需要新值时重新获取，避免留存大量历史视图。应用层提供异步入口，界面不需要持有 Trainer 或解码 Tensor。

## 激活与模型输出

- `sampleIDs` 只列出当前分区的训练样本 ID。请求中只要有一个验证、测试或未知 ID，整批抛 `invalid("sampleID")`。`activations(sampleIDs:)` 每次接受 1～32 个 ID，保留顺序。`activations(input:)` 接受一个未经标准化的原始 Float 向量，宽度取决于任务（2、1、784）。自定义向量的 `sampleID` 为 nil。
- 使用模型自身预处理，调用既有 `forwardForTraining`，丢弃输入层和线性中间缓存，仅返回隐藏层激活与最后的 Linear 层。每层从 0 编号，`rawOutput` 是二分类单个 logit、十类 logits 或回归值。
- `statistics` 含最小值、最大值及算术均值。用 Double 累加避免大 Float 求和溢出，结果为 Float。非有限输入抛 `EngineError.nonFinite`，层内异常抛含层号的 `layerFailure`。收到错误应提示异常，禁止用零填充。成功结果均有限。训练路径不额外存储激活。

## 权重图

`weights(layer:)` 从 0 开始，最后一层是输出层。`rows` 为输入数，`columns` 为输出数。输入 i 到输出 j 的参数为 `weights[i * columns + j]`，输出 j 的偏置为 `biases[j]`。`statistics` 与 `absoluteStatistics` 仅统计权重及其绝对值，均不含偏置。绝对值直方图的下界为 0、0.01、0.1、0.5、1，左闭右开，末桶包含所有 ≥1 的值。越界抛 `invalid("layerIndex")`。

## 二维预测网格

`boundary(resolution:)` 只接受 Points 和 Noisy Points。只返回训练分区的真实坐标、标签、ID，两个坐标轴的范围也仅由这些点确定。范围只服务于展示，不重新拟合归一化参数。每轴 2～128 点，默认 64，含两端。行 r 列 c 对应 `grid[r * resolution + c]`，从左下角开始，x 先增大，y 后增大。屏幕坐标反转由界面处理。

单次最多 16,384 点，每批最多 256 点，批次之间检查任务取消。使用训练预处理及相同前向计算，稳定 Sigmoid 给出类别 1 概率，logit ≥ 0 判为 1。分辨率非法或任务不符抛 `EngineError.invalid`。不写入文件，不推进游标或随机流。

## 样本分区约束

就绪、活动、暂停、已完成和历史检查点使用同一规则。活动视图取训练器的训练 ID，其他视图从选中快照取训练 ID。完成训练后仍可继续调参，因此图表不会自动解锁测试标签。验证损失、准确率和混淆矩阵仍可按轮查询。

应用通过 `charts.sampleIDs` 选择样本，不按数组位置猜测 ID。预设 Noisy Points 的 100 个点中，图表仅显示实际训练的 72 个点。新实验按其真实分区选择，数量随种子、数据及划分策略确定。底层调用 `ModelSnapshot.boundary(in:sampleIDs:resolution:)` 必须显式传入选区。原始数据加载方法仅供 ExperimentCore 内部使用。此约束防止绘图和调参时误用保留集，不提供本地资源的访问控制。
