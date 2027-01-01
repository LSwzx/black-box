# NeuralEngine 数学与结构设计

阶段二确定计算语义，阶段三已实现 Windows 核心包。本文约定计算语义。[训练系统](TRAINING_SYSTEM_DESIGN.md)定义时间顺序，[测试策略](TESTING_STRATEGY.md)给出可核对的预期值，[接口设计](API_DESIGN.md)约定 Swift 边界。

## 1. 基线与职责

核对提交 `9ba794d` 的 [README](../README.md)、[架构](ARCHITECTURE.md)、[路线图](ROADMAP.md)、[初始决策](decisions/0001-initial-architecture.md) 和 [测试规划](TESTING.md) 后确认，四包和测试目录仅有占位文件，尚无清单、实现或数据集。以下差异按阶段二任务书处理，保留原文作为历史记录。

| 初始化约定 | 本阶段采用的约定 |
|---|---|
| 初始决策 D3 采用 Double，旧测试以 10⁻⁶ 为起点 | 生产计算统一 Float，独立高精度差分参考仅用于测试 |
| D4 将批次、轮次和指标全部交给 ExperimentCore | NeuralEngine 内的 Trainer 管理同步训练状态，Metrics 计算指标。ExperimentCore 管数据来源、后台任务、进度和持久化 |
| 路线图先建 Xcode 工程，数据集待选 | 先在 Windows 独立验证四包。固定二维点二分类、MNIST 子集和正弦回归。Mac 后接入 |
| 交叉熵输出约定待定 | 分类输出原始分数 logits，交叉熵直接接收分数。回归输出连续值 |

网络只有顺序连接的稠密层。每层只需一个局部导数和两次矩阵乘法即可反传。手动反传能直接检查每层形状、缓存和梯度，覆盖全部三种任务，无需计算图、算子注册或通用自动求导。

| 组件 | 输入 → 输出 | 状态与依赖 |
|---|---|---|
| Tensor | 形状和连续元素 → 向量或矩阵 | 只依赖标准库 |
| Activation | 预激活 → 激活值，缓存与上游梯度 → 局部梯度 | 无状态，使用逐元素数学函数 |
| Layer | 输入矩阵 → 本层输出，反向得到输入及参数梯度 | 持有权重、偏置和激活种类，使用 Tensor、Activation |
| LossFunction | 输出、目标 → 数据损失标量和输出梯度 | 仅使用 Tensor 与任务对应的目标 |
| NeuralNetwork | 输入 → 预测，或输入与目标 → 损失及逐层梯度 | 持有有序 Layer，组织前向、逆序反向和 L2 |
| Optimizer | 参数、完整梯度 → 候选参数和新状态 | 持有优化器状态，不持有网络引用 |
| Metrics | 冻结预测、目标 → 分区统计 | 使用损失的只读计算路径，无反向缓存 |
| Trainer | 校验过的数据、配置 → 进度、TrainingMetrics、快照 | 独占网络、优化器、采样与历史，调用以上组件 |

依赖从 Trainer 流向计算组件，最终到 Tensor。梯度按层索引存入临时 `LayerGradient` 数组，优化器只消费这些值。下层不持有 Trainer，计算过程中没有文件、界面、并发或诊断回调。包内测试可直接调用内部算子。

## 2. Tensor 的最小契约

`Shape.vector(n)` 与 `Shape.matrix(rows: r, columns: c)` 区分秩。`Tensor` 用 `ContiguousArray<Float>` 存放行主序元素，形状创建后固定。维度必须为正，先检查乘积是否溢出，再核对元素数。向量下标为 `i`，矩阵下标为 `i*c+j`，均从零开始。先分轴检查再计算偏移，禁止列越界落入下一行。公开读写抛出带轴、索引和形状的错误。内部循环只在入口验证后使用已证明合法的范围。

| 操作 | 形状契约与结果 |
|---|---|
| 矩阵乘法 | `[m,k] × [k,n] → [m,n]`，结果元素为 $\sum_{p=0}^{k-1}A_{ip}B_{pj}$，按 p 递增累加 |
| 转置 | `[m,n] → [n,m]`，将 `A[i,j]` 写入新矩阵 `T[j,i]`，不共享可写视图 |
| 加、减、逐元素乘 | 秩与各维完全相同，输出保持原形状。元素数相同不足以判定合法 |
| 标量 | 每个元素加、减、乘或除一个有限 Float，除数不能为零 |
| 偏置与求和 | `addingBias` 专用于 `[B,n]` 加 `[n]`，逐行加。`sumRows` 沿样本轴求和得到 `[n]` |
| 组批 | 按样本索引复制整行，输入 `[B,d₀]`，B 是实际行数，单样本保留 `[1,d₀]` |

不做隐式广播、向量自动升维、高维张量、GPU 或表达式系统。形状错误在计算前抛出，不截断、不补零。Float 约有七位十进制有效数字，长归约受累加顺序影响，接近的两次损失相减会丢失有效位。训练、缓存和 Adam 状态用 Float，计数器用整数。固定顺序并检查有限性，差分误差另行校准。

## 3. 网络、初始化与前向传播

输入只提供特征，隐藏层数 H 为 1～3，每层宽度 4～64，可独立选 ReLU、Sigmoid 或 Tanh。最后一层编号 $L=H+1$，激活固定为 Linear。宽度限制只适用于隐藏层。设 $A_0=X$，第 $l$ 层有

$$
W_l\in\mathbb R^{d_{l-1}\times d_l},\quad b_l\in\mathbb R^{d_l},\quad
Z_l=A_{l-1}W_l+\mathbf 1_B b_l^\top,\quad A_l=f_l(Z_l).
$$

$Z_l,A_l$ 均为 $B\times d_l$。例，二维点网络 `2→4→1`，三行输入依次得到 `[3,4]` 和 `[3,1]`。偏置长度分别为 4 和 1。

偏置置零。ReLU 层使用 He 均匀初始化，半宽 $\sqrt{6/d_{l-1}}$。其他层用 Xavier 均匀初始化，半宽 $\sqrt{6/(d_{l-1}+d_l)}$。按输入到输出、层内行主序取随机数 $u\in[0,1)$，写入 $(2u-1)$ 乘半宽。避免全零权重导致的对称性。

| 激活 | 前向值 a | 局部导数 |
|---|---|---|
| ReLU | $\max(0,z)$ | $z>0$ 时为 1，其余为 0，零点取约定值 |
| Sigmoid | 非负时 $1/(1+e^{-z})$，负时 $e^z/(1+e^z)$ | $a(1-a)$ |
| Tanh | $\tanh(z)$ | $1-a^2$ |
| Linear | $z$ | 1 |

训练时每批保留一次 $A_0,\ldots,A_L$ 和各隐藏层 $Z_l$。第 l 层取前一激活求权重梯度，ReLU 用 Z 判符号，Sigmoid 和 Tanh 复用 A。输出直接取 $A_L=Z_L$。缓存只属于本批和这版权重，梯度计算完即释放。推理不保留整条链，可选观测只复制指定层与样本。

## 4. 输出与损失

`LossFunction` 由任务唯一推导，所有分支返回一个 Float 数据均值及与输出同形的梯度。令 $z=A_L$。分类阈值与概率变换只用于解释或评估，反传入口已包含相应导数。

| 任务 | 输入 | 输出及目标 | 损失与预测 |
|---|---|---|---|
| 二维点二分类 | `[B,2]` | `[B,1]` 分数，B 个整数 0 或 1 | `binaryLogits`，概率为 Sigmoid，分数 ≥ 0 判 1 |
| MNIST 子集 | `[B,784]` | `[B,10]` 分数，B 个 0～9 类别索引 | `multiclassLogits`，概率为 Softmax，最大分数并列取最小索引 |
| 正弦拟合 | `[B,1]` | `[B,1]` 实数，目标同形 | `mse`，直接取线性输出 |

**均方误差**。对每行 D 个输出取全元素均值，当前 D 为 1。

$$
L_{\rm data}=\frac{1}{BD}\sum_{i,j}(z_{ij}-y_{ij})^2,\qquad
G_{ij}=\frac{2(z_{ij}-y_{ij})}{BD}.
$$

**二元交叉熵**。每行标量直接使用稳定形式，避免饱和后取概率对数。

$$
L_{\rm data}=\frac1B\sum_i[\max(z_i,0)-y_i z_i+\operatorname{log1p}(e^{-|z_i|})],\qquad
G_i=\frac{\sigma(z_i)-y_i}{B}.
$$

其中 $\operatorname{log1p}(x)=\ln(1+x)$，直接调用对应数学函数，避免小量与 1 相加时被舍入。

**多类交叉熵**。逐行设 $m_i=\max_j z_{ij}$，$s_{ij}=z_{ij}-m_i$，$q_i=\sum_j e^{s_{ij}}$。最大项的指数为 1，分母至少为 1。先移位再相减，避免大数抵消。

$$
p_{ij}=e^{s_{ij}}/q_i,\qquad
L_{\rm data}=\frac1B\sum_i(\log q_i-s_{i,y_i}),\qquad
G_{ij}=\frac{p_{ij}-\mathbf 1[j=y_i]}{B}.
$$

禁止先算 Softmax 再对可能下溢成零的概率取对数。上述 G 均为 $\partial L_{\rm data}/\partial Z_L$。目标数量、类型、标签范围及有限性在索引前验证。极端输入导致差值、平方或归约溢出时停止该步，报告层和操作，不把异常值替换成零。

## 5. 手动反向传播与正则化

从 $\delta_L=G$ 开始，按 $l=L,\ldots,1$ 执行。先用本批旧权重计算全部梯度。

$$
L_{\rm reg}=\frac{\lambda}{2}\sum_l\sum_{i,j} W_{l,ij}^2,\qquad
L_{\rm total}=L_{\rm data}+L_{\rm reg}.
$$

$$
\nabla W_l=A_{l-1}^{\top}\delta_l+\lambda W_l,\qquad
\nabla b_l=\sum_{i=1}^{B}\delta_{l,i,:},\qquad
\frac{\partial L}{\partial A_{l-1}}=\delta_l W_l^\top.
$$

若 $l>1$，链式法则给出

$$
\delta_{l-1}=(\delta_l W_l^\top)\odot f'_{l-1}(Z_{l-1}).
$$

形状依次为 `[d前,d后]`、`[d后]`、`[B,d前]`。第一层可省略输入梯度。G 已除以实际 B，偏置按行求和，权重与偏置均不得再平均。L2 只加到权重梯度一次，不除以 B，不影响输入梯度。不得在反向循环内更新参数或原地覆盖还要使用的 A、Z。

## 6. 优化器与提交点

令 $\theta$ 为任一参数，$g$ 为上一节完整梯度。固定学习率 $\eta>0$，$\lambda\ge0$，均须有限。SGD 无动量，$\theta'=\theta-\eta g$，只保存类型和学习率，提交次数由 Trainer 记录。

Adam 对每层权重和偏置分别维护同形的 m、v，初始全零。全网共用步号 t，初值零，每个成功批次加一。以下 t 是本次候选步号。

$$
m_t=\beta_1m_{t-1}+(1-\beta_1)g,\qquad
v_t=\beta_2v_{t-1}+(1-\beta_2)g^2,
$$

$$
\hat m_t=m_t/(1-\beta_1^t),\quad \hat v_t=v_t/(1-\beta_2^t),\qquad
\theta'=\theta-\eta\frac{\hat m_t}{\sqrt{\hat v_t}+\varepsilon}.
$$

平方、开方和除法逐元素执行。默认 $\beta_1=0.9,\beta_2=0.999,\varepsilon=10^{-8}$，两个系数均在 $[0,1)$，稳定项有限且为正，位于根号外。用步号重算幂，不另存递推幂。恢复必须同时恢复超参、步号及全部 m、v，检查形状、有限性和 v 非负。

两种优化器都接收含 $\lambda W$ 的梯度。Adam 的一、二阶矩因此包含正则项，禁止再做独立权重衰减。全部候选参数与状态通过检查后，Trainer 同时提交参数、优化器和游标。任一失败则保留上一提交点。

## 阶段 4.6 只读模型分析

`ModelSnapshot` 复用网络形状校验、`Preprocessing.apply`、`forwardForTraining` 与推理函数。按需计算激活，去掉输入层，保留 Linear 输出。权重按输入行和输出列导出，绝对值分桶不含偏置。统计均值与坐标插值使用 Double 中间量，训练权重、前向和反向仍为 Float。

二分类边界使用原始空间均匀采样，先应用已保存的训练预处理，再用稳定 Sigmoid 将 logit 转成类别 1 概率。实际类别沿用评估中的零阈值。每批最多 256 个网格点，不改变模型状态或数据划分。训练批次不新增激活留存。详见[可视化接口](VISUALIZATION_API_DESIGN.md)。
