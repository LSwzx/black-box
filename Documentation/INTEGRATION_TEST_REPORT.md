# 阶段四联合验收报告

Windows 11 build 26300，x86_64，Swift 6.4.4，使用本机命令行。项目基线 `7a073b3`。无 Apple 平台构建。原先发布测试发现为零的问题及修正对照见[阶段三审查](STAGE3_AUDIT.md)。

## 实际结果

四个包分别执行 `swift build --disable-automatic-resolution` 成功。以下数字来自 Swift Testing 最终汇总，每列为同一组测试的不同构建，不能相加作为独立用例数。时间单位为秒，不含编译。

| 包或测试工程 | 调试通过 | 发布通过 | 调试耗时 | 发布耗时 |
|---|---:|---:|---:|---:|
| NeuralEngine | 34 | 34 | 50.898 | 1.617 |
| StorageCore | 4 | 4 | 0.130 | 0.157 |
| ExperimentCore | 10 | 10 | 4.938 | 5.056 |
| ResearchCore | 7 | 7 | 0.003 | 0.001 |
| Tests/Integration | 4 | 4 | 22.816 | 21.757 |
| 合计 | 59 | 59 | | |

调试和发布各失败 0 项。初次定位联合测试时路径错误导致重跑了引擎测试，未把该次结果计入联合验收。更正路径后以独立测试工程的四个用例为准。

## 场景与断言

| 场景 | 实际验证 |
|---|---|
| 1～4 创建、配置、启动、保存 | fullWorkflow 用两个 48 单元 ReLU 隐藏层、Adam 0.01、批量 8、种子 42 完成 60 轮，确认完成状态及最新快照 |
| 5～6 关闭、重载和曲线 | 释放首个管理器，用相同目录创建新管理器，核对 60 条历史、快照和记录。pausedReload 另外验证暂停再开、回归曲线不产生准确率 |
| 7 复现 | 重新创建同配置实验，新 ID，实际分区、历史、权重、偏置、Adam 矩、游标和随机状态一致 |
| 8 比较 | 同配置的验证损失变化为零。另建 L2 为 0.01、12 轮的实验，返回两个真实差异，曲线分别保留 60 和 12 点 |
| 9～10 诊断及只读 | 分析后复核摘要证据、报告确定性、原记录以及存储字节。ResearchCore 的编译依赖只有 ExperimentRecords，测试宿主负责组合其余包 |
| 11 损坏 | corruptAndRestore 将最新 state.bin 截断为 20 字节。普通读取报告 corrupt，从上一代另建记录，继续最后一轮后历史与原结果一致 |
| 12 中断 | 另用两个独立进程检查未主动暂停时的恢复，详见下节。单元测试还覆盖批次中断、未发布目录和写入失败 |
| 预设 | bundledExperiment 加载真实已完成样本，验证过拟合提示。改名后重复导入保留新名称，不额外创建实验 |

带噪实验最后三轮训练损失分别约为 0.3363、0.4079、0.3370，验证损失约为 0.6536、0.6914、0.7062。诊断依据是持续损失差距，准确率并非每一轮都较高。末轮验证矩阵为 [[7,0],[3,4]]，真实类别 1 有 3/7 被判为 0。分类混淆是观察结果，过拟合是可能解释。

## 跨进程恢复

独立探针在第 1 轮保存后从运行状态直接退出，退出码 73，没有调用暂停、取消或额外保存。第二次启动读到中断状态，完成第 30 轮并从头重跑。两份完整训练快照相等，第二进程退出码 0。该试验独立于上表的用例计数，不等同于整机掉电。

## 可重复执行

在仓库根的 PowerShell 运行。每次查看输出中的非零测试数和退出码。探针应使用新的临时目录。

```powershell
foreach ($path in 'Packages/NeuralEngine','Packages/StorageCore','Packages/ExperimentCore','Packages/ResearchCore','Tests/Integration') {
    foreach ($mode in 'debug','release') {
        swift test --package-path $path -c $mode --disable-automatic-resolution
        if ($LASTEXITCODE -ne 0) { throw $path }
    }
}
swift build --package-path Tests/Integration -c release --product InterruptionProbe
$bin = swift build --package-path Tests/Integration -c release --show-bin-path
$probe = Join-Path $bin 'InterruptionProbe.exe'
$root = Join-Path $env:TEMP ([guid]::NewGuid().ToString())
& $probe interrupt $root
if ($LASTEXITCODE -ne 73) { throw '未到达中断点' }
& $probe resume $root
if ($LASTEXITCODE -ne 0) { throw '恢复验证失败' }
```

## 离线与限制

清单只含本地路径，核心源码未发现网络调用、登录、在线推理、SwiftUI、Accelerate 或 CoreML。离线资源包括本地生成的二维点和正弦数据、随包的 500 行 MNIST 及完整示例记录。另在子进程设置 HTTP、HTTPS、ALL 代理为不可用的本地端口，清空免代理列表，限制 Git 只使用 file 协议，运行 `swift test -c release --disable-automatic-resolution --skip-build`，四项联合测试通过。未关闭主机网卡，未进行系统级网络抓包。

测试中出现过 Swift 工具链的 WinSDK wchar_t 模块警告，编译器恢复后构建成功。未验证苹果平台、映射网络盘、多进程同时写入或物理断电。测试时长也不代表最终应用三分钟操作体验。规则判断需要用户结合实际数据核对。

## 2027-01-01 阶段 4.5 重新验收

审计基线为 `eb004a2`。Windows 11、Swift 6.4.4、x86_64。四个包与联合工程的两种配置分别执行 `swift build` 与 `swift test`，都禁用依赖自动解析。以下时间是 Swift Testing 报告的秒数，不含构建。

| 工程 | Debug 通过 | Release 通过 | Debug 秒 | Release 秒 |
|---|---:|---:|---:|---:|
| NeuralEngine | 35 | 35 | 26.174 | 0.628 |
| StorageCore | 4 | 4 | 0.134 | 0.131 |
| ExperimentCore | 21 | 21 | 7.647 | 7.648 |
| ResearchCore | 9 | 9 | 0.003 | 0.001 |
| Integration | 4 | 4 | 19.935 | 9.450 |
| 合计 | 73 | 73 | | |

各配置失败 0 项。原有 59 项保留，新增 14 项。`fullWorkflow` 对比分析前后的文件和原实验值，确认研究器没有写回。当前环境重跑从头复现得到相同训练快照，调整后比较仍使用真实历史。其他三项覆盖完成示例、损坏恢复、暂停重载。

独立 Release 进程在第 1 轮后以预期码 73 退出，另一进程 `resume` 恢复至第 30 轮，完整快照与重新训练相等，退出码 0。额外设置无效的本机 HTTP、HTTPS、ALL 代理，清空 NO_PROXY，并限制 Git 只使用 file 协议，使用 `--skip-build` 复跑 Release 联合测试，4 项全部通过，耗时 10.270 秒。本次未关闭主机网卡。附加运行不重复计数。

性能实测、失败路径与剩余边界见[阶段 4.5 加固报告](STAGE4_5_HARDENING_REPORT.md)。
