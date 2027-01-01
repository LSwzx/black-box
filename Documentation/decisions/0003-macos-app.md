# 0003 · macOS 原生应用工程与阶段五验收

2027-01-01。以 GitHub `main` 的 `05beb1b` 为起点，包含 StorageCore 修复 `4abbd5a`。同步前后本地与远端基线一致，旧验收分支保留在本地。此次没有重复摘取提交或改动后端。

## 工程选择

- 根目录的 [BlackBox.xcodeproj](../../BlackBox.xcodeproj) 包含唯一的 macOS 应用目标和共享方案 BlackBox。应用标识为 `com.simonwang.blackbox`。SwiftUI 的 Window 生命周期管理一个工作窗口，NavigationSplitView 承载五个功能入口，NavigationStack 打开详情。
- 五个包各自支持 macOS 13 及以上。应用用到 macOS 14 提供的 Observation、类型化环境注入和 ContentUnavailableView，因此应用最低部署版本设为 14.0。Xcode 27.3 编译成功，arm64 可执行文件的 LC_BUILD_VERSION 记录最低系统 14.0。此次仅在 macOS 27.3.1 实机运行。
- 工程通过相对路径引用 Packages 下的 NeuralEngine、StorageCore、ExperimentCore、ResearchCore、BlackBoxApplication。应用源码只导入最后一个业务模块。网络图只读取配置，宽层最多显示八个节点，数字标注完整宽度。连线用于呈现拓扑，颜色不表示训练权重。
- App 负责装配和导航。Features 下五个目录分别拥有 Views 与 ViewModels。Shared 提供界面组件、主题和库索引。目录索引只保留服务、列表摘要和加载状态。实验详情、训练历史、研究报告与创建草稿由各页面管理。文件目录初始化移出主线程，使用一个 BlackBox 服务集合，页面任务取消后不再发布加载结果。
- 沙盒使用 Application Support 下的 `BlackBox/Experiments`。仅在建立新目录时调用 openDemo，导入包内真实已完成的 Noisy Points，标示为 Bundled example。已有库按 list 读取，损坏项禁用打开，不覆盖旧记录。应用不读取仓库的个人实验目录，不修改包内样例。MNIST 数据与示例由 ExperimentCore 资源包提供。
- 启用应用沙盒，无网络客户端或服务端权限，无外部模型、账号或下载步骤。使用本机临时签名，不包含分发证书和公证。没有新增 iOS、测试或其他平台目标。

## 体验路径

1. 在 Xcode 选 BlackBox 和 My Mac，按 ⌘R。首次打开 Dashboard 可见实验数、示例、网络结构与训练损失。
2. 用 Open experiment 打开详情。示例有两个宽度为 48 的隐藏层，训练 60 轮。进入 Training Monitor 查看保存的损失，再到 Researcher 查看已有结果的建议。分析不会修改实验。
3. 用 New Experiment 进入 Network Builder，输入名字，从四种本地数据预设中选择一项，点击 Create Experiment。新记录处于 Ready 状态。退出并重启后在 Experiments 中检索和打开。

本次只提供预设创建、只读损失曲线和只读诊断。尚未实现自定义层编辑、训练启动与暂停、完整图表、建议应用和多实验对照界面。未提交参赛版本。

## 实测记录

设备为 M1 MacBook Pro、8 GB 内存，系统为 macOS 27.3.1（26C91），Xcode 27.3（27C47），Apple Swift 6.4.4，macOS SDK 27.3。只使用本机，没有启动模拟器。

| 检查 | 结果 |
| --- | --- |
| 工程打开及依赖 | 用 Xcode 打开工程，生成本机窗口状态。xcodebuild -list 显示一个应用目标，五个依赖全部解析为本地包 |
| 编译 | Debug、Release 均成功。Swift 6 语言模式，严格并发检查为 complete，未发现并发警告。构建提示未使用 App Intents，跳过其元数据提取。使用临时签名时 Xcode 停用强化运行时，沙盒仍启用 |
| 独立启动 | 两种构建均可从本机应用包直接启动，Release 退出后重新启动成功。应用包约 6.3 MiB，包含真实实验快照与 MNIST 文件 |
| 导航与详情 | 独立测试沙盒中检查窗口渲染和点击事件，依次进入概览、示例详情、实验列表、监控、诊断和创建页面。示例最后训练损失 0.3370，验证损失 0.7062，诊断显示可能过拟合及类别混淆 |
| 新建和恢复 | 在隔离测试窗口选择 Sine Wave，创建 Local Sine Study。退出进程再启动，概览显示两项，从列表打开新记录，状态 Ready，已保存 0/30 轮，结构为 1 → 16 → 1。正式应用库没有写入这条测试记录 |
| 离线与权限 | 核查签名、随包资源和运行期间进程的网络套接字。无网络权限，采样时没有网络套接字。未修改系统网络设置 |
| 内存 | 正式 Release 第二次启动后用 vmmap 采样，物理内存占用约 46.6 MiB，进程截至该时点的峰值约 75.6 MiB。仅代表单个已完成示例的概览场景，不代表训练或大型库的峰值 |

窗口自动化工具未能读取应用界面。交互验证改用仓库外的临时副本，只替换测试沙盒标识并挂载进程内 AppKit 探针，向自身窗口发送点击、输入并检查渲染和落盘数据。正式目标不含探针。本次未在 Xcode 中进行人工 UI 复核。

## 本机构建复现

在仓库根目录运行下列命令。构建产物不纳入版本控制。

```sh
for mode in Debug Release; do
  xcodebuild -project BlackBox.xcodeproj -scheme BlackBox \
    -destination 'platform=macOS,arch=arm64' -configuration "$mode" \
    -derivedDataPath build/DerivedData -disableAutomaticPackageResolution -jobs 3 build || break
done
open build/DerivedData/Build/Products/Release/BlackBox.app
```
