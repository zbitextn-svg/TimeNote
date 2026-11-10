# TimeNote

面向 macOS 的本地项目笔记与时间记录工具，使用 SwiftUI 和 SQLite 开发。另有 iPhone 版（开发中，见下文「iPhone 版」）。

## 功能

- 项目创建、复制、归档与恢复；侧边栏显示每个项目的场记条数与最近记录日期
- 侧边栏：项目可置顶；⌘ 点选 / ⇧ 连选多个项目后批量归档、恢复、删除；把项目拖到「已归档」即归档，拖回「进行中」即恢复；「已归档」整行点击展开 / 收起
- 主场记：开始输入时自动锁定时间戳（输入框左侧显示橙色「已锁定」，点一下改为现在），Enter 提交；按日期分组显示；可编辑、删除（支持撤销）；
  往下翻看旧记录时右下角出现「回到最新」
- **收藏**：点每条场记最左边的 ☆ 收藏（编辑中也能点，也可右键）；可「只看收藏」；导出的 Excel / PDF / 文本里用 ★ 标出并高亮收藏的场记。
  鼠标移到场记上，右侧出现回放、复制、删除按钮
- 文本标签页，自动保存；标签右上角 × 可删除
- **录音与实时转写**（macOS 26）：一边录音一边在本机转成文字（普通话、粤语、English），录音不上传；
  录音期间记下的场记可一键从对应位置回放；转写的句子可插入为场记；录音时没来得及转写的会在停止后自动补转写；
  可选择输入设备（USB 话筒、声卡、耳机麦克风）；应用异常退出时录音会在下次启动时恢复
- 附件导入（拖入窗口任意位置）、附件弹出面板、在访达中显示
- 全局搜索（中文子串匹配，空格分隔多个关键词），包括录音转写的文字
- 导出：文本（.txt）、Excel 场记单（.xlsx）、PDF 场记单（A4 排版）、**完整资料包**（.zip，含场记单、录音文字和原始录音）；
  录音文字会附在各种导出格式中
- **同步**（V1.3 起提供，测试中）：在 iCloud 云盘里选一个共享文件夹，多台 Mac、iPhone 和同事之间自动同步场记、文本标签、附件、录音与转写；
  每 5 秒同步一次，同一条记录以最后修改的为准
- 数据库备份与恢复、窗口置顶

### 快捷键

| 快捷键 | 作用 |
| --- | --- |
| ⌘N | 新建项目 |
| ⌘T | 新建文本标签 |
| ⌘L | 回到主场记输入框 |
| ⌘F | 搜索 |
| ⌘1 … ⌘9 | 切换标签 |
| ⌘E | 导出项目（选择格式） |
| ⇧⌘R | 开始 / 停止录音 |
| ⌥⌘R | 显示 / 隐藏录音面板 |
| ⌥空格（录音面板） | 播放 / 暂停 |
| ⇧⌘C | 复制当前标签全部内容 |
| ⌥⌘A | 显示/隐藏附件面板 |
| ⇧⌘B | 立即备份 |
| ↑ / ↓（输入框内） | 调出最近的输入 |

## 开发环境

- 运行：macOS 26 或更高版本（录音转写依赖 macOS 26 的 SpeechAnalyzer；安装包通过 `LSMinimumSystemVersion` 限制）
- 编译目标仍为 macOS 14（`Package.swift`）：用命令行工具以 macOS 26 为编译目标时，编出的程序会在主线程执行器检查处崩溃；
  语音相关代码用 `@available(macOS 26.0, *)` 隔离
- Swift 6.1 或更高版本（Xcode 16.3+ 或对应的 Command Line Tools）
- 无第三方 Swift 包依赖，使用系统 SQLite 3

在仓库根目录执行：

```sh
swift build
swift test
swift run TimeNoteApp
```

也可以通过 Xcode 打开 `Package.swift`。

### 使用临时数据开发

设置环境变量 `TIMENOTE_DATA_DIR` 后，应用会把数据库和附件放在该目录，而不是 `~/Library/Application Support/TimeNote/`：

```sh
TIMENOTE_DATA_DIR=/tmp/timenote-dev swift run TimeNoteApp
```

DEBUG 构建中再加上 `TIMENOTE_DEMO_SEED=1`，会在空数据库里写入一组演示数据。测试中的 `TimeNoteStore` 均使用临时目录，不会读写真实数据。

`scripts/dev_watch.sh` 是一个本地监听脚本：检测到 `.dev/trigger` 变化后执行 build / test / run 等步骤，并以临时数据启动独立的 "TimeNote Dev" 应用（通过 `open` 启动，麦克风权限记在 TimeNote Dev 名下），便于远程协作调试。

### 同步的实现（方案 B：共享文件夹）

见 `Sources/TimeNoteApp/Sync.swift`。每台设备的数据仍在本地 SQLite；开启同步后，数据库触发器把本地变更写入 `sync_outbox`，
同步时写成本设备的变更文件 `devices/<设备编号>/journal-日期.jsonl`（只追加、只有本设备写），再读取其他设备的变更文件合并到本地
（按变更时间 last-writer-wins，缺少上级记录的变更暂存在 `sync_pending` 稍后重试）。附件与录音文件复制到共享文件夹的 `media/`。
以后换成 iCloud（CloudKit）时只需要替换交换变更这一层。

DEBUG 构建可用 `TIMENOTE_SYNC_FOLDER=<文件夹>` 直接开启同步，便于用两个数据目录在一台 Mac 上测试。

### iPhone 版（开发中）

iPhone 版与 Mac 版共用 `Sources/TimeNoteApp/` 里的数据、同步、录音转写和导出代码，手机界面在 `iOS/TimeNote/`。
Xcode 工程由脚本生成，增删共用文件或 iOS 界面文件后重新运行：

```sh
python3 scripts/gen_ios_project.py
```

需要完整的 Xcode（27 及以上，含 iOS 26+ 模拟器）。在模拟器上编译：

```sh
xcodebuild -project iOS/TimeNote.xcodeproj -target TimeNote -sdk iphonesimulator CODE_SIGNING_ALLOWED=NO build
```

也可以直接用 Xcode 打开 `iOS/TimeNote.xcodeproj` 运行。iPhone 版要求 iOS 26（本机转写依赖 SpeechAnalyzer）。
手机界面：项目列表与搜索 → 项目页（场记 / 文本页标签、底部输入栏锁定时间、录音按钮）→ 录音与文字（回放、逐句插入场记）、导出与分享（系统分享面板）、同步设置（从「文件」里选 iCloud 云盘文件夹，保存书签以便下次启动继续访问）。

限制与说明：

- 没有加入 Apple 开发者计划时，只能用自己的 Apple ID 免费签名装到自己的手机上（7 天后需重新安装）；分发给其他人需要开发者计划（TestFlight / App Store）。
- 模拟器的麦克风使用 Mac 的输入设备；没有麦克风的 Mac（如 Mac Studio）上，在模拟器里开始录音会因音频服务超时而闪退，录音需要在真机或有麦克风的 Mac 上测试。
- DEBUG 构建同样支持 `TIMENOTE_DEMO_SEED=1` 和 `TIMENOTE_SYNC_FOLDER`，用 `SIMCTL_CHILD_` 前缀传给模拟器里的应用，例如
  `SIMCTL_CHILD_TIMENOTE_SYNC_FOLDER=/path/to/folder xcrun simctl launch booted com.frey.TimeNote.ios`。
- 图标源文件为 `design/AppIcon-iOS.svg`（铺满画布，圆角由系统添加）。

### 录音开发注意事项

- 没有麦克风的 Mac（如 Mac Studio、Mac mini）上，`AVAudioEngine` 安装 tap 会抛出 Objective-C 异常并闪退，因此开始录音前必须先确认有输入设备（`AudioInputDevices`）。
- 音频线程（tap 回调）里不要创建 `@MainActor` 的 `Task` 或切换到主线程刷新界面，实测会导致主线程执行器检查崩溃；电平由主线程每 0.1 秒读取。
- 使用 `SpeechTranscriber` 前要先 `AssetInventory.reserve(locale:)`，否则模型状态一直是「supported」而不是「installed」，转写不会开始。
- 开发版每次重新编译签名都会变化，系统会再次询问麦克风权限。

## 打包应用

当前版本：**V1.3.0**（`Sources/TimeNoteApp/AppInfo.swift`，侧边栏左下角也会显示）。

```sh
zsh scripts/package_app.sh
```

版本号只在 `AppInfo.swift` 里写一次，打包脚本和 iPhone 工程都从这里读取。发布新版本前用脚本更新版本号（同时更新 README、CLAUDE.md 和 iPhone 工程）：

```sh
python3 scripts/bump_version.py          # 修订号 +1，例如 1.3.0 → 1.3.1
python3 scripts/bump_version.py minor    # 新功能，例如 1.3.1 → 1.4.0
```

发布到 GitHub（推送 main、创建 Release、上传安装包；需要已在钥匙串里保存 GitHub 登录）：

```sh
zsh scripts/publish_release.sh 发布说明.md
```

输出位于 `dist/TimeNoteV1.3.0.app` 和 `dist/TimeNoteV1.3.0.zip`。安装包要求 macOS 26，并包含麦克风与语音识别的权限说明。可用 `APP_VERSION`、`BUNDLE_NAME` 环境变量覆盖。当前构建使用本地 ad-hoc 签名，未经过 Apple 公证。

只安装了命令行工具（没有 Xcode）时，较新的 SDK 中 SwiftUI 依赖宏插件，可能需要指定较旧的 SDK，例如 `SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk zsh scripts/package_app.sh`。

## 应用图标

图标源文件在 `design/`：`AppIcon.svg` 为标准版，`AppIcon-small.svg` 为 16 / 32 px 的简化版（线条更粗、细节更少，保证小尺寸清晰）。`Sources/TimeNoteApp/Assets.xcassets/AppIcon.appiconset/` 中的 PNG 由它们导出，修改图标时请同时更新这两处。

## 项目结构

| 路径 | 用途 |
| --- | --- |
| `Sources/TimeNoteApp/ContentView.swift` | SwiftUI 界面 |
| `Sources/TimeNoteApp/RecordingViews.swift` | 录音按钮、录音面板、转写文字与播放器 |
| `Sources/TimeNoteApp/TimeNoteStore.swift` | 应用状态及交互逻辑 |
| `Sources/TimeNoteApp/TimeNoteStore+Recording.swift` | 录音、转写、回放的状态与流程 |
| `Sources/TimeNoteApp/RecordingService.swift` | 麦克风采集、输入设备、录音文件整理与恢复 |
| `Sources/TimeNoteApp/LiveTranscriber.swift` | 本机语音转写（实时与文件） |
| `Sources/TimeNoteApp/ReportExport.swift` | Excel / PDF 场记单与完整资料包（zip） |
| `Sources/TimeNoteApp/SQLiteDatabase.swift` | 数据库、搜索与持久化 |
| `Sources/TimeNoteApp/Models.swift` | 数据模型和时间处理 |
| `Sources/TimeNoteApp/*Service.swift` | 附件、备份恢复、导出及窗口管理 |
| `Sources/TimeNoteApp/Platform.swift`、`Sync.swift` | Mac / iPhone 差异封装；共享文件夹同步 |
| `iOS/TimeNote/` | iPhone 版界面（工程由 `scripts/gen_ios_project.py` 生成） |
| `Tests/TimeNoteAppTests/` | Swift Testing 测试 |
| `scripts/` | 应用打包与开发监听脚本 |
| `design/` | 应用图标源文件（SVG） |
| `docs/` | 历史产品需求与开发方案，仅作背景参考 |

## 数据与备份

应用数据位于 `~/Library/Application Support/TimeNote/`，包括 `timenote.sqlite`、附件与录音（`attachments/<项目>/recordings/`）。V1.2 只新增了 `recordings`、`transcript_segments` 两张表；V1.3 给 `log_entries` 加了 `mark`（0 无、1 收藏），给 `projects` 加了 `pinned_at`（置顶时间），并新增同步用的 `sync_*` 表与触发器。旧数据库打开时自动补建表和列，原有数据不变。开发时运行应用也会访问这一目录，修改存储逻辑前请先备份。仓库不包含用户笔记、数据库、附件或本地构建结果。

此仓库源代码来自与 `dist/TimeNoteV21.app` 同级的本地开发目录。现有应用包未提供可核对的源码提交标识，因此不能保证与该二进制逐字节对应。

## 使用 Claude Code 继续开发

克隆仓库后，在项目根目录启动 Claude Code。`CLAUDE.md` 包含架构、验证命令及数据兼容性要求。可以从以下任务开始：

> 先阅读 CLAUDE.md 和 README.md，检查当前实现并运行 swift test，再根据我的需求做小步修改。涉及数据库变更时保持旧数据兼容，并报告验证结果。

## 许可证

[MIT](LICENSE)
