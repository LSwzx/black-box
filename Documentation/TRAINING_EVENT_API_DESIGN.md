# 训练事件接口

应用使用 `try await app.training.events(for: id)` 取得 `AsyncStream<ExperimentEvent>`。训练由 `start` 单独启动。每次订阅有独立队列，必须先注册再启动才能接收第一条消息。允许对就绪、运行、暂停与中断实验注册，已终止的实验应查询详情与历史。中途加入只接收之后发生的消息。

## 顺序与语义

同一管理器使用递增的 `sequence`，按发布顺序交付，跨实验可能不连续，重开后不延续。每条含实验 ID、状态、当前和总轮数、已提交批数与本轮总批数，批数包含末尾不足批量的一批。0 表示尚未提交首批。轮号从 1 开始。

| kind | 发布条件 | 指标与状态 |
|---|---|---|
| trainingStarted | 启动记录成功写盘 | running |
| epochStarted | 首轮或上一轮保存成功后 | running，新轮批数 0 |
| batchProgress | 已完成参数更新的批次 | running，不提供估算损失 |
| epochCompleted | 本轮训练与验证指标随检查点保存成功 | metrics 属于刚结束的轮次，最后一轮状态 completed，其他为 running |
| trainingPaused | 暂停检查点已保存 | paused，订阅保留 |
| trainingResumed | 续训成功 | running，不重复发送本轮开始 |
| trainingCancelled | 取消状态已保存 | cancelled，结束订阅 |
| trainingCompleted | 最后一轮 epochCompleted 之后 | completed，附最后一轮 metrics，结束订阅 |
| trainingFailed | 已启动的后台训练或保存失败 | failed，若为引擎错误附 failure，结束订阅 |

`metrics.training` 和 `metrics.validation` 包含真实 dataLoss 与分类或回归指标。Accuracy 只来自 classification，回归使用 MAE。操作被拒绝时调用直接抛错。等待后台任务用 `wait`，存储错误通过调用或等待抛出。若写入失败，以最后成功保存的代为恢复依据。

## 节流与生命周期

在管理器 actor 的提交点调用 `yield`，不等待消费者处理。每轮按总批数的八分之一向上取整作为步距，中间进度至少间隔 100 毫秒，末批必发。连续训练每轮至多 8 个进度点。评估分块不重复广播。每位观察者使用无丢弃队列，保留轮末与控制事件，适合本项目几十轮的小实验。慢订阅者仍会占用与待消费事件数成比例的内存。

取消消费任务只移除该订阅，不取消训练。显式取消实验、完成或失败会结束所有相关流，删除或隔离实验也会关闭流。界面离开时应取消消费任务。重开进程时从详情和历史重建，再注册新流。
