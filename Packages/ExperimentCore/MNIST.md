# 离线 MNIST 测试夹具

用于内部离线实验，与 NeuralEngine 测试夹具字节一致。数据作者为 Yann LeCun、Corinna Cortes、Christopher J. C. Burges。数据来自 [CVDF 托管的 MNIST 镜像](https://github.com/cvdfoundation/mnist)。原始数据权利归数据作者，本仓库的代码许可证不适用于此第三方数据。可参阅 [DeepTrackAI 的数据许可说明](https://github.com/DeepTrackAI/MNIST_dataset) 与 [CC BY-SA 3.0](https://creativecommons.org/licenses/by-sa/3.0/)。本抽样整理按 CC BY-SA 3.0 提供。最终应用使用前需另行复核原始授权和英文署名，本包包含该样本文件。

Codex 在开发期间从四个 IDX 文件按原顺序选取每个数字最先出现的 40 条训练来源样本和 10 条测试来源样本。未重绘或修改像素。训练与运行阶段不联网。

文件 mnist.bin 每条 785 字节，首字节为 0～9 的标签，后续为 28×28 行主序灰度值。前 400 条按类别分层划分训练和验证，末 100 条独立保留。版本 1 的 SHA-256 为 6B42035A1B7DC588F1C23AE6C0E40AC11234D8403D8667F506D921676B974917。
