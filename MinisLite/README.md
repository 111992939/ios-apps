# MinisLite

一个跑在 iPhone 上的轻量 AI Agent。对标 Minis，但**不内嵌 Linux rootfs**，安装包量级 **5–8 MB**（Minis 约 100–150 MB）。

## 它能做什么

| 模块 | 能力 |
|---|---|
| 对话 | 多 Provider、工具调用（最多 8 轮）、工具结果可展开 |
| Provider | OpenAI 兼容（DeepSeek / Moonshot / 硅基流动 / 通义 / Ollama）、Anthropic、Gemini |
| 子 Agent | 独立上下文 + 独立工具集 + 可并发（默认 3），可取消、可查看过程 |
| 控制台 | 40+ 命令：ls/cd/cat/grep/sed/sort/uniq/tr/find/tree/diff/stat/du/curl/base64/sha256sum… |
| Python | CPython 经 Pyodide 编译为 WebAssembly，支持标准库与 micropip |
| JavaScript | JavaScriptCore，内置同步 `httpGet()` |
| 代码 | 沙盒文件树、编辑、保存、预览（编辑 AI 生成的网站） |
| 浏览器 | WKWebView，可输网址或搜索 |
| 记忆 | `GLOBAL.md` + 每日日志，可按关键词检索 |
| 技能 | `skills/<名字>/SKILL.md`，提示词包 |
| 系统 | 日历、提醒、通知、OCR、定位、剪贴板、TTS、设备信息 |
| 余额 | DeepSeek `/user/balance` 一键查询 |

## 体积为什么小

| 项 | Minis | MinisLite |
|---|---|---|
| Linux rootfs（iSH/Alpine） | 60–90 MB | — |
| Alpine 包与缓存 | 30–60 MB | — |
| Python | 包含在 rootfs 内 | Pyodide，**按需下载**，不占包体 |
| 第三方依赖 | 有 | **0** |
| **合计** | **约 100–150 MB** | **约 5–8 MB** |

代价：跑不了 `apk add`、`gcc`、`ffmpeg`。需要 Linux 二进制时，用 Pyodide 的 `micropip` 或改用远程 API。

## 编译

需要 macOS + Xcode 15+。

### 方式一：XcodeGen（推荐）

```bash
brew install xcodegen
cd MinisLite
xcodegen generate
open MinisLite.xcodeproj
```

在 Signing & Capabilities 里选你的 Team，然后 Run。

### 方式二：手动建工程

1. Xcode → New Project → iOS App，名字 `MinisLite`，Interface **SwiftUI**，Language **Swift**
2. 删掉自动生成的 `ContentView.swift` 和 `MinisLiteApp.swift`
3. 把 `MinisLite/` 下所有 `.swift` 拖进工程（勾选 Copy items if needed）
4. 把 `Info.plist` 的内容合并进 Target 的 Info（或直接把 INFOPLIST_FILE 指向它）
5. 加 `Assets.xcassets`（已在目录里）
6. Build

### 没有 Mac 的替代方案

- **GitHub Actions**：用 `macos-14` runner + `xcodebuild` 出 ipa（需要配置签名证书）
- **Swift Playgrounds（iPad）**：能编译运行，但部分系统框架（EventKit/Vision）支持有限
- **AltStore / Sideloadly**：只在有已签名的 ipa 时才有用，不能替代编译

## 首次使用

1. 打开「设置」→ 添加 Provider → 填入 API Key（存系统 Keychain）
2. 回「对话」页，左下角 `cpu` 图标切换模型
3. 让它写个网页试试：`帮我做一个落地页，存到 work/index.html`
4. 去「代码」页 → 点文件名 → 预览

## Python 说明

首次调用 `python_exec` 会从 jsDelivr 拉取 Pyodide（约 10 MB），缓存在 WKWebView 的存储里。
之后离线可用。装包：

```python
import micropip
await micropip.install("numpy")
```

注意：`numpy` / `pandas` 等大包首次需下载，且 wasm 下速度约为原生 1/3。

## 目录结构

```
MinisLite/
├── MinisLiteApp.swift     入口 + TabView
├── Models.swift           Provider / 消息 / 工具定义
├── Store.swift            AppState、UserDefaults 持久化
├── Keychain.swift         API Key 存储
├── LLM.swift              三家协议 + 余额
├── Tools.swift            工具注册与分发
├── Console.swift          控制台命令解释器
├── PythonRunner.swift     Pyodide 桥
├── SubAgent.swift         子 agent 池
├── Memory.swift           记忆
├── Skills.swift           技能
├── SystemTools.swift      日历/提醒/通知/OCR/定位
├── ChatView.swift         对话
├── ConsoleView.swift      控制台 UI
├── EditorView.swift       文件树 + 编辑器 + 预览
├── BrowserView.swift      浏览器
├── TasksView.swift        子 agent / 记忆 / 技能面板
├── SettingsView.swift     Provider 管理 + 余额
├── WebView.swift          WKWebView 包装
└── Info.plist             权限声明
```

## 已知限制

- 控制台不是真 Linux，是 Swift 实现的命令子集 + JS/Python 引擎
- Python 首次加载依赖网络（可自行把 Pyodide 打进 Bundle 换取离线，代价 +10 MB）
- 后台任务受 iOS 限制，长期定时任务建议配 Shortcuts 自动化
- 无 iCloud 同步、无 MCP、无外部文件夹挂载（Minis 有，本版故意舍去以控制体积）

## 安全

- API Key 存 Keychain，不进 UserDefaults
- 所有文件操作限制在 `Documents/work/`
- 无第三方代码，无遥测
