# 环境检查记录与已知风险

> 检查时间：2026-12-30（Asia/Shanghai）
> 检查地点：助手侧云端工作环境（Linux），以及 Today 中可见的老王设备清单

## 1. 云端工作环境（实际执行检查的机器）

| 项目 | 结果 |
| --- | --- |
| 操作系统 | Debian GNU/Linux 12 (bookworm)，x86_64，内核 6.18 |
| Git | ✅ `git version 2.39.5` |
| GitHub CLI | ✅ `gh 2.108.0`，已登录账号 `LSwzx` |
| 访问 GitHub | ✅ `https://github.com` 与 `https://api.github.com` 均可访问（HTTP 200） |
| Swift 工具链 | ❌ 未安装 `swift` / `swiftc` |
| Xcode | ❌ Linux 上不存在 `xcodebuild` / `xcrun`，也不可能安装 |
| 其他 | Python 3 可用（与开发无关） |

**结论**：这台云端 Linux 机器足以完成本次初始化（建目录、写文档、git 提交、建 GitHub 仓库并推送），但**不能编译 Swift，也不能运行 Xcode 工程或测试**。

## 2. 老王的设备（来自 Today 设备列表）

| 设备 | 系统 | 能否作为 Black Box 主开发环境 |
| --- | --- | --- |
| iPad | iPadOS 27.2 | ❌ 没有 Xcode。可装 Swift Playgrounds 做单文件 App Playground（备赛用），但未验证能否承载本项目的 Xcode 工程 + 多个本地 Swift Package + 测试目标；至少不是任务书要求的主开发环境 |
| Windows 电脑（WZX） | Windows | ❌ 无法运行 Xcode 27 / 编译 SwiftUI 应用 |
| iPhone | iOS 15.8 | ❌ 不具备开发能力 |

**结论**：按任务书"主开发环境：Xcode 27"的要求，**目前老王手头没有任何能运行 Xcode 27 的设备**。这是正式开发启动前必须解决的第一问题，与是否使用 iPad 的 Swift Playgrounds 备赛（Swift Student Challenge 2027，1 月备赛高峰）是两笔时间/设备上的冲突。

## 3. 可行的替代路径（公开信息，2026-12-30 核实）

1. **GitHub Actions 云端 macOS runner（可立即使用，但只覆盖构建与测试）**
   - GitHub 已提供 GA 的 Xcode 27 镜像，runner 标签为 `xcode-27`（arm64）。
     来源：[GitHub Changelog（2026-10-15）](https://github.blog/changelog/2026-10-15-xcode-27-runner-image-generally-available/)、[actions/runner-images README](https://github.com/actions/runner-images)。
   - 公开仓库使用标准 GitHub-hosted runner **免费**（不计入额度）。
     来源：[GitHub Docs — GitHub Actions billing](https://docs.github.com/en/billing/concepts/product-billing/github-actions)。
   - 能做：`xcodebuild` 编译、`swift test`、逻辑层与 ViewModel 测试。
   - 不能做：SwiftUI 实时预览、交互式调试、在设备上运行 App。迭代 UI 会明显变慢。
2. **借用 / 租用 / 云 Mac 跑真正的 Xcode 27**：唯一能完整满足任务书"主开发环境"的方式；具体来源由老王决定。
3. **暂缓 App 与 Features，先推进核心包**：四个核心包只依赖 Foundation，理论上可在 Linux Swift 工具链或 `xcode-27` runner 上开发与测试；`App/` 与 `Features/`（SwiftUI）仍必须有 Xcode。这只能算缓兵之计，不算完成技术路线要求。

## 4. 本次初始化未受阻的项目

- 仓库、目录骨架、文档、`.gitignore`、初始提交：均已完成，不依赖 macOS。
- 未做的事（按任务书停止条件有意为之）：没有创建 `Package.swift`、`BlackBox.xcodeproj`、任何 Swift 源文件或测试目标——这些留给正式开发第 1 周，且其中 Xcode 工程部分依赖上面的环境问题先解决。

## 5. 待解决

- [ ] 正式开发前确定 Xcode 27 的访问方式（云 Mac / 借用 / 或先以 Actions 作为构建测试通道）。
- [ ] 任务书未写明目标平台（macOS / iPadOS / 双平台），建 Xcode 工程前需确定。
- [ ] 1 月备赛与四周计划的冲突需要排优先级（见 [ROADMAP.md](ROADMAP.md)）。
