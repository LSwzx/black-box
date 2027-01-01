# Black Box · Mac 开发环境审计

检查日期为 2027-01-01，采用本机时间（UTC+8）。项目路径为 `blackbox/`。

**环境与修复复核结论**　完整 Xcode 27.3 已安装并选定，GitHub 认证与仓库访问正常。首次启动已完成，Swift、SwiftPM 和 iOS SDK 已通过验证。StorageCore 的 Sendable 错误已修复。应用接口包通过 macOS、iOS 模拟器及真机 SDK 编译。复核时 iOS 运行时仍在下载，双设备启动尚未验证。

## 初始环境

| 检查 | 实测结果 |
| --- | --- |
| `sw_vers`、`uname -m` | macOS 27.3.1，构建号 26C91，Apple Silicon（arm64） |
| `df -h .` | 安装前数据卷总容量 460 GiB，可用约 231 GiB |
| Xcode 与命令行工具 | 应用目录和 Spotlight 均未检出 Xcode。命令行工具目录有残留，缺少 usr/bin 和 CLTools_Executables 安装凭据，未选定开发目录。系统自带的命令入口无法调用工具链 |
| Git | 原有 /usr/local/bin/git 2.15.0，已配置 osxkeychain，缺少有效的提交用户名和邮箱 |
| GitHub CLI | 未找到 gh |
| 辅助工具 | Python 3.9.7 已可运行。当前会话能调用 ChatGPT 内置的 Node.js v24.24.0，未发现独立 Node.js、npm、Homebrew 或 VS Code |
| 项目目录 | 空目录，无 .git，无法追溯克隆前的本地分支或未推送提交 |

## 仓库恢复与检查

通过已连接的 GitHub 账号找到 [LSwzx/black-box](https://github.com/LSwzx/black-box)，核对 README、包名和项目阶段后，用 `git clone https://github.com/LSwzx/black-box.git .` 取回现有历史。未新建远端仓库或执行 git init。

- `git remote -v` 显示 origin 的拉取与推送地址均为 `https://github.com/LSwzx/black-box.git`。
- `git status -sb` 显示 main 跟踪 origin/main，克隆后工作区干净。`git rev-list --left-right --count HEAD...origin/main` 返回 0、0，即无领先或落后提交。
- `git ls-remote --exit-code origin refs/heads/main` 与本地 HEAD 均为 `872c48ddc92c0c64961819c1142c312e4da7fb85`。`git fsck --full` 无报错。已验证公开仓库的 HTTPS 读取，未测试推送。
- Documentation 原有 23 个受版本控制的文件。Tests 下有 Integration、CheckPlatforms.ps1，以及仅含占位文件的 AppTests、FeatureTests。
- 以下目录均存在 Package.swift，清单声明 Swift 工具版本 6.0。文件数量仅统计各包 Tests 目录内的 Swift 文件，不代表测试通过数。

| 目录 | 测试源文件数 |
| --- | ---: |
| Packages/NeuralEngine | 15 |
| Packages/StorageCore | 1 |
| Packages/ExperimentCore | 10 |
| Packages/ResearchCore | 1 |
| Packages/BlackBoxApplication | 1 |
| Tests/Integration | 2 |

## 安装及配置记录

1. **GitHub CLI** 从 [GitHub 官方发行页](https://github.com/cli/cli/releases/tag/v2.108.0) 获取 macOS arm64 压缩包。网络中断导致初次文件不完整，未安装校验失败的文件。断点续传后共 14,320,655 字节，使用 `shasum -a 256 -c -` 与官方 API 提供的 SHA-256 值 `1d64e18a3b08c9c22109179b4c7e71efee59851afdcf36a67f0dbedbb77dc509` 比对通过。安装到 `~/.local/bin/gh`，在 `~/.zprofile` 末尾追加仅在路径缺失时生效的 PATH 设置，保留原有内容。旧会话可使用完整路径。
2. **Git 身份** 使用已连接账号和仓库唯一历史作者相符的 LSwzx 及 GitHub 隐私邮箱，仅设置本仓库的 user.name 和 user.email。`git var GIT_AUTHOR_IDENT` 验证通过。未改全局 Git 配置。
3. **Apple 工具** 已用 `xcode-select --install` 请求安装，并通过 `softwareupdate --list` 确认可用版本。仅指定 `softwareupdate --install 'Command Line Tools for Xcode 27.3-27.3'`，未请求系统升级。已打开 [Apple 官方 Xcode 商店页](https://apps.apple.com/app/xcode/id497799835)。27.3 是命令行工具候选版本，不能据此确认完整 Xcode 版本。
4. **辅助工具** `python3 --version` 和 `node --version` 返回上表版本。未发现 package.json、Brewfile 或本阶段需用 npm 的步骤。已通过官方渠道直接安装 gh，无需额外安装 Homebrew。未安装可选编辑器或额外 Swift 版本。

## 首次检查的验证结果（安装完整 Xcode 前）

| 命令 | 实测结果 |
| --- | --- |
| `git --version` | 2.15.0 |
| `gh --version` | 新开的 zsh 登录终端返回 2.108.0 |
| `gh auth status` | 未登录 |
| `gh repo view LSwzx/black-box --json nameWithOwner,url` | 要求先登录，尚未验证本机 gh 的认证访问 |
| `xcode-select -p` | /Library/Developer/CommandLineTools |
| `pkgutil --pkg-info=com.apple.pkg.CLTools_Executables` | 安装回执版本 27.3.0.0.1796019205 |
| `/usr/bin/git --version` | 命令行工具附带 Apple Git 2.54.0，原默认 Git 仍为 2.15.0 |
| `xcodebuild -version`、`xcodebuild -showsdks` | 仅有命令行工具，均提示需要完整 Xcode |
| `swift --version`、`swiftc --version`、`swift package --version` | Apple Swift、编译器、SwiftPM 均为 6.4.4，目标为 arm64-apple-macosx27.3.0 |
| `xcrun --find swiftc`、`xcrun --sdk macosx --show-sdk-version` | /Library/Developer/CommandLineTools/usr/bin/swiftc，macOS SDK 27.3 |
| `swiftc main.swift -o check` 后运行可执行文件 | 在临时目录编译并运行，输出 Swift OK |
| `swift package --package-path <包目录> --scratch-path <临时目录> describe` | 上述六个包均解析成功 |
| `xcrun --sdk iphoneos --show-sdk-path`、`xcrun --sdk iphonesimulator --show-sdk-path` | 均找不到 SDK |
| `xcrun simctl list devices available` | 未找到 simctl，无法验证 iPhone 和 iPad 设备 |

## 首次检查的项目构建结果

执行 `swift build --package-path Packages/BlackBoxApplication --scratch-path "$tmpdir" --disable-automatic-resolution`，其中 tmpdir 由 mktemp -d 创建。构建返回 1。编译器在 `Packages/StorageCore/Sources/StorageCore/FileStore.swift:32:17` 报错。FileStore 声明遵循 Sendable，但属性 fm 的类型 FileManager 在当前 macOS SDK 下不符合该协议。此错误发生在现有源码编译阶段，不能归为工具安装失败。按本阶段范围保留源码，未运行完整测试套件。

## 二次检查（2027-01-01 18:29 至 18:34，UTC+8）

| 命令或检查项 | 本次实测结果 |
| --- | --- |
| `sw_vers`、`uname -m`、`df -h .` | macOS 27.3.1（26C91），arm64，约 223 GiB 可用 |
| `xcodebuild -version` | Xcode 27.3，构建号 27C47。应用内存在 Mac App Store 安装回执 |
| `xcode-select -p` | /Applications/Xcode.app/Contents/Developer |
| `pkgutil --pkg-info=com.apple.pkg.CLTools_Executables` | 原有 27.3 命令行工具仍在，未重复安装 |
| `git --version`、`git rev-list --left-right --count HEAD...origin/main` | 2.15.0，main 领先 0、落后 0。实时查询远端 main 与本地 HEAD 一致 |
| `gh --version`、`gh auth status` | 2.108.0，LSwzx 已登录，活动账号使用 HTTPS |
| `gh repo view LSwzx/black-box --json nameWithOwner,url,viewerPermission` | 返回目标仓库，账号权限为 ADMIN。未执行写操作 |
| 目录复核 | 五个本地包和 Tests/Integration 均有 Package.swift 与 Tests 目录，原有文档仍在 |
| `xcodebuild -checkFirstLaunchStatus` | 最初返回 69，打开 Xcode 完成首次启动后复测返回 0 |
| `swift --version`、`swiftc --version`、`swift package --version` | 均为 6.4.4。`xcrun --find swiftc` 指向 Xcode.app 内的 XcodeDefault.xctoolchain |
| `xcodebuild -showsdks`、`xcrun --sdk iphoneos --show-sdk-path`、`xcrun --sdk iphonesimulator --show-sdk-path` | iOS 真机与模拟器 SDK 均为 27.3，路径均在完整 Xcode 内 |
| `xcrun --sdk <平台> swiftc -typecheck -sdk <SDK 路径> -target <目标> <临时文件>` | 导入 UIKit 并引用 UIDevice，arm64-apple-ios16.0 和 arm64-apple-ios16.0-simulator 两个目标均通过 |
| `swift package --package-path <包目录> --scratch-path <临时目录> describe` | 六份清单均解析成功 |
| `xcrun simctl list runtimes`、`xcrun simctl list devices available` | simctl 可执行。首次查询两个列表均为空。能列出设备型号，但仍需安装运行时 |

### 修复前的构建结果

在现有包目录执行 `xcodebuild -scheme <包名> -destination 'generic/platform=iOS Simulator' -derivedDataPath <临时目录> -disableAutomaticPackageResolution CODE_SIGNING_ALLOWED=NO build`。通用模拟器目标可验证编译，无法证明具体设备已成功启动。

| 验证对象 | 结果 |
| --- | --- |
| NeuralEngine，通用 iOS 模拟器目标 | 构建成功 |
| BlackBoxApplication，通用 iOS 模拟器目标 | 构建失败，退出码 65 |
| BlackBoxApplication，macOS，使用首次检查的 swift build 命令 | 构建失败，退出码 1 |

后两项均指向 `Packages/StorageCore/Sources/StorageCore/FileStore.swift:32:17`。编译器判定遵循 Sendable 的 FileStore 包含非 Sendable 的 FileManager 属性 fm。完整 Xcode 下可以复现。未改动代码或降低编译检查等级，未运行完整测试套件。

### 二次检查状态

- **已安装并验证**　Xcode 27.3、命令行工具、Swift 与 SwiftPM 6.4.4、macOS 及 iOS SDK、Git、gh 认证和仓库访问均已通过上述检查。
- **已安装但尚未验证**　模拟器工具与设备型号已存在，尚未实测 iPhone 和 iPad 启动。
- **下载中**　首次确认无运行时后，执行 `xcodebuild -downloadPlatform iOS -architectureVariant arm64`，由 Apple 下载 iOS 27.3 Simulator（24C64，8.99 GB）。18:33 时进度为 0.1%。下载结束后由本机临时进程复查运行时及两类设备。本报告已经更新，原复查进程不会覆盖本次记录。若本机重启或进程被终止，自动复查可能无法执行。
- **需要人工操作**　当前无待办授权。Xcode 首次启动与 GitHub 登录均已完成。
- **安装失败**　截至二次检查未发现新的安装失败。StorageCore 编译问题单独记录。

本次未重复安装 Xcode 或变更 Git 配置。仅本报告未跟踪，暂存区与已跟踪文件无差异。未提交、推送、修改业务代码、创建 App、升级系统或调整安全设置。


## StorageCore 修复后复核（2027-01-01）

同一套 Xcode 27.3、Swift 6.4.4 和 iOS 27.3 SDK 下，移除 FileStore 保存的 FileManager 引用后，原编译错误不再出现。保留 Swift 6 的 Sendable 检查和现有持久化格式。

- macOS 下四个核心包与 BlackBoxApplication 均构建成功。StorageCore 的 Debug、Release、线程检测各通过 6 项。ExperimentCore 35 项、BlackBoxApplication 4 项、联合测试 5 项均通过。跨进程恢复后快照与从头训练完全一致。
- StorageCore 和 BlackBoxApplication 均通过 arm64 模拟器及真机 SDK 编译。未执行设备运行测试。
- Windows 缺少可用执行环境，本次未实测。复现命令、并发覆盖范围和限制见 [Sendable 修复报告](audit/SENDABLE_FIX_REPORT.md)。
