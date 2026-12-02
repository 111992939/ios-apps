# SideloadLite

iOS 侧载工具：导入 IPA → 签名 → 安装 → **7 天自动续签**。

对标 AltStore / SideStore，但代码量小、无第三方依赖、结构清晰，方便你接自己的签名后端。

---

## 一、先说清楚：为什么 App 不能自己签名

iOS 沙盒里，App 无法调用 `codesign`，也无法访问开发者证书私钥的签名能力。所以**任何侧载工具都必须有一个签名端**。开源世界的两条路线：

| 方案 | 签名端在哪 | 是否需要电脑 | 续签方式 |
|---|---|---|---|
| **AltStore** | Mac/PC 上的 AltServer | 需要，同一 WiFi | 电脑定时重签 |
| **SideStore** | 手机本地 + anisette 服务器 | 只需一次配对 | 手机自动重签 |

SideloadLite **三种模式都支持**，用设置页切换。

---

## 二、三种后端模式

### 1. 远程签名服务（默认，最省事）

你自己搭一个 HTTP 服务，接口约定：

```
GET  /health
     → 200 OK

POST /sign           (multipart/form-data)
     ipa        : 文件
     filename   : 原文件名
     bundle_id  : 可选，要求签成的包名

     200 → JSON {"manifest_url": "https://.../m.plist", "bundle_id": "..."}
        或 直接返回签名后的 IPA 二进制
```

服务端做什么：用 Apple ID 登录 → 申请开发证书 → 注册设备 UDID → 签名 → 生成 OTA 清单。

可以直接用现成的开源实现，比如 `AltSign` + `anisette-v3-server` 组合，或参考 SideStore 的 server 部分。

**这个模式本工程是完整可用的**，只差你的服务端。

### 2. 局域网 AltServer（AltStore 兼容）

填 `http://192.168.1.10:6969` 和 Apple ID。手机与电脑同一 WiFi 即可。

走 AltServer 的 `/sign` 端点。适合已经有 AltStore 环境的人。

### 3. 设备本地签名（SideStore 路线）

**这是唯一能做到「完全不用电脑」的方案**，但核心是几万行 Apple 私有 API 逆向（AOSKit / anisette / FairPlay），我不可能重写。

代码里已经留好接入点：`SigningProvider.swift` 的 `LocalBackend`，判断 `#if canImport(AltSign)`。

接入步骤：

```swift
// Package.swift 里加
dependencies: [
    .package(url: "https://github.com/SideStore/AltSign.git", branch: "main"),
    .package(url: "https://github.com/SideStore/minimuxer.git", branch: "main"),
]
```

然后 `LocalBackend.sign` 里按 AltSign 的 API 补：
1. 用 anisette 数据登录 Apple ID（2FA）
2. 申请证书 / App ID / 注册设备
3. 用 `ZSign` 或 `ldid` 签名 IPA
4. 返回 `SignResult(ipaData:)`

这一步需要你（或你的开发者）动手，README 只给方向和结构。**没有 AltSign 时它会明确报错，不会假装成功。**

---

## 三、7 天续签怎么实现的

免费开发者账号证书 **7 天**过期。iOS 不允许精确定时唤醒，所以做了三层兜底：

```
① BGAppRefreshTask —— 到期前 2 天起，系统给机会就跑
② 前台检查       —— 每次回到 App 立刻检查，过期马上重签
③ 本地通知       —— 到期前 24 小时提醒你打开 App
```

代码位置：`RenewalScheduler.swift`

| 函数 | 作用 |
|---|---|
| `register()` | App 启动时注册 BGTask，**必须在 `init()` 里调用** |
| `scheduleNext()` | 按最早过期时间提交下一次后台请求 |
| `checkOnForeground()` | `scenePhase == .active` 时调用 |
| `renewAllExpiring()` | 批量续签临期与已过期的 App |

续签一次后 `expiresAt = now + 7 天`，`apps.json` 持久化，重启不丢。

**诚实说明**：iOS 的后台唤醒由系统决定，可能延迟。所以"7 天自动续签"在真机上通常是"6.5～7 天内完成，最坏情况靠通知提醒手动点一下"。这是所有侧载工具的共同限制，不是本工程的缺陷。

---

## 四、目录结构

```
SideloadLite/
├── SideloadLiteApp.swift       入口 + scenePhase 前台检查 + 文件分享接收
├── Core/
│   ├── Models.swift            SignedApp / SigningProfile / BackendConfig
│   ├── ZipReader.swift         极简 ZIP 读取（deflate 用 Compression）
│   ├── IPAParser.swift         读 Info.plist、图标、解析 mobileprovision
│   ├── LocalHTTPServer.swift   NWListener 迷你 HTTP，本地 OTA
│   ├── Installer.swift         manifest.plist 生成 + itms-services
│   ├── SigningProvider.swift   三种后端：远程 / AltServer / 本地
│   ├── SideloadStore.swift     状态、持久化、签名安装流程
│   └── RenewalScheduler.swift  7 天续签调度
├── Views/
│   ├── LibraryView.swift       App 列表、倒计时、导入确认
│   └── SettingsView.swift      后端配置、证书、日志
└── Info.plist
```

---

## 五、编译

```bash
brew install xcodegen
cd SideloadLite
xcodegen generate
open SideloadLite.xcodeproj
```

选 Team，Run。首次运行要允许本地网络与通知。

**注意**：本 App 自己也需要签名才能装到手机上（首次用 Xcode 直连安装即可）。

---

## 六、已知限制

| 项 | 说明 |
|---|---|
| 本地 OTA 用明文 HTTP | iOS 对 `itms-services` 常要求 HTTPS。被拒时改用远程签名服务返回的 `manifest_url`（通常已是 https） |
| 后台唤醒不精确 | 见上文第三节 |
| 卸载 | 本 App 不能卸载其他 App，只能在列表里移除记录 |
| UDID 注册 | 免费账号每 7 天可注册的设备数有限，多设备需在服务端处理 |
| AltSign 未内置 | 需要你按第四节接入 |

---

## 七、使用前请确认

- 只在你**自己的设备**上安装你**有权使用**的 App
- 免费开发者账号的证书由 Apple 签发，用于自用开发；转售或大规模分发违反 Apple 开发者协议
- 签名服务端会接触你的 Apple ID 凭据，请只使用你**自己搭建并审计过**的服务
- 本项目不包含任何绕过 Apple 授权、破解付费 App 的功能
