# Muse多号 — 设计文档（v1）

## 1. 背景

用户：iPhone 12 Pro，iOS 16。需求：一个能同时登录多个 Meta Muse（muse.ai）账号的 App，类似叠号。

叠号失败的原因（实测）：
- 多账号隔离依赖 iOS 17+ 的 `WKWebsiteDataStore(forIdentifier:)`；iOS 16 上不可用。
- 内嵌 WKWebView 的 Meta 登录页在该设备上“继续”按钮始终不亮（即使逐字输入邮箱），疑似 WebView 内核/JS 问题。
- 从电脑 Chrome 导出的 Cookie 导入后也无法登录。
- 同类工具 Muse Switcher iOS 版同样要求 iOS 17.0+。

结论：登录不能依赖网页登录页；隔离不能依赖 iOS 17 的 API。

## 2. 认证研究（原生登录）

### Muse 的认证方式

- Muse 是 Cookie 会话制。关键 Cookie：`hatch_sess`（约 886 字符）、`hatch_gw`、`hatch_native_auth_device`。
- 会话校验：`POST https://muse.ai/api/auth/check` → `{ok, access_token, viewer_id}`。本 App 用它作为“登录成功”的判定。
- 聊天本身是 Noise/Protobuf WebSocket（`wss://hatch.metaaivm.com/v1/noise`，token 来自 `POST /api/hatch/token`，约 25 分钟有效）。本 App 不自己实现聊天协议——Cookie 齐全后直接加载 muse.ai 网页版，由页面自己完成后续流程。

### 原生登录引擎（MetaLoginService）

1. `GET https://muse.ai/`，跟随服务端重定向到 Meta 登录页（与叠号 WebView 看到的是同一页）。
2. 用正则解析登录 `<form>`：action URL、隐藏字段、邮箱/密码字段名。
3. `POST` 邮箱 + 密码 + 隐藏字段。
4. 按结果分流：
   - 成功 = muse.ai 会话 Cookie + `/api/auth/check` 返回 `ok=true` → `.success(cookies:)`。
   - 检查点（URL 或正文含 `checkpoint`）→ `.needsVerification`，提示用户去浏览器完成验证，再粘贴 Cookie。
   - 含验证码输入框的页面 → `.needsTwoFactor`，保留本次会话（仅内存，含密码），请用户输入验证码后继续提交；任何终态都会清除该会话与密码。
   - 密码错误标记 → `.wrongPassword`。
   - 其他 → `.failed(message:)`，附带仅主机名的诊断，不泄露细节。

### Cookie 粘贴

- 解析 Netscape cookies.txt 或 JSON 数组（Chrome 的 Get cookies.txt LOCALLY 导出格式）。
- 只保留 `.muse.ai` / `.meta.com` 的 Cookie；导入前用 `/api/auth/check` 校验，失败不建账号。

### 诚实的不确定性（未证明）

- Meta 的登录页可能已是 JS 驱动（无可解析表单）、或在登录时触发 CAPTCHA / 设备检查；引擎遇到这些情况会明确报告 `.failed` / `.needsVerification`，并引导改用 Cookie 粘贴——不会假装登录成功。
- 账号必须已设置 Meta 密码。Google 绑定账号（无密码）需先在 Meta 账号中心设置密码。
- 本引擎未在真机上验证过：需用户在手机上实测后才能说“原生登录可用”。

## 3. iOS 15/16 会话隔离设计

约束：`WKWebsiteDataStore(forIdentifier:)` 需要 iOS 17+；iOS 15/16 只能用 `nonPersistent()` 或共享的 `default()`。

方案（MuseWebView.swift）：
- 每个账号一个独立的 `WKWebsiteDataStore.nonPersistent()`，在内存中持有（`MuseWebViewStore` 的字典）。
- 会话 Cookie 持久化在钥匙串（`kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`，每账号一个 blob）；打开账号对话前把 Cookie 注入该账号的数据存储；`WKHTTPCookieStoreObserver` 在 Cookie 变化时（约 2 秒防抖）把新 Cookie 写回钥匙串，覆盖轮换。
- 切换账号 = 换一个 WebView，永不登出其他账号。
- iOS 17+ 运行时分支改用 `WKWebsiteDataStore(forIdentifier: account.id)`（持久化），钥匙串仍作备份。
- 代价：非持久化存储在 App 重启后丢失 localStorage / IndexedDB；muse.ai 的认证是 Cookie 制，重新注入 Cookie 即可恢复会话，页面本地状态从头开始。

代理与时区（v1 的诚实边界）：
- 代理：仅作用于原生登录请求的 URLSession（`connectionProxyDictionary`）。WKWebView 在 iOS 17 之前没有公开的按存储代理 API，因此对话页面走系统网络。
- 时区：仅保存，不注入页面（页面注入是 v2）。

## 4. 安全

- 密码：只在内存中存在于一次登录尝试期间（含二次验证等待期），终态后清除；永不写入磁盘、钥匙串、日志、聊天。
- 会话 Cookie：钥匙串，每账号独立。
- 账号元数据（名字、邮箱、代理、时区）：UserDefaults JSON，无密码。
- 仓库中没有任何密钥、密码或用户数据。

## 5. iOS 15 API 规则（构建时逐项核对）

- `NavigationView` + `.navigationViewStyle(.stack)`，不用 `NavigationStack` / `NavigationSplitView`。
- 不用 `scrollContentBackground` / `toolbarBackground` / `ContentUnavailableView` / `Grid` / `safeAreaInset` / 多参 `onChange`。
- `.alert(isPresented:)` 用 `Alert` 结构体写法。
- SF Symbols 只用长期存在的名称。
- `if #available(iOS 17, *)` 只用于 identifier 存储分支。
- `MinimumOSVersion` 15.0：Info.plist、swiftc `-target arm64-apple-ios15.0`、actool `--minimum-deployment-target 15.0` 三处一致，构建脚本与工作流双重校验。

## 6. 构建（无 Mac、无签名）

- GitHub Actions `macos-15` runner；选 Xcode 时以 iPhoneOS SDK 与已装模拟器 runtime 匹配为准（Xcode 16.0 的 iOS 18.0 SDK 在 runner 上没有对应 runtime，actool 会失败；通常选中 Xcode 26.x），否则用默认 Xcode。
- `build.sh`：`swiftc -parse-as-library -O -swift-version 5 -target arm64-apple-ios15.0` 编译 `native/*.swift`；`actool` 编译 Assets.xcassets；PlistBuddy 合并图标部分 plist；`PkgInfo` 为 `APPL????`；IPA 打包时 Info.plist 先入 zip（侧载/签名工具按 zip 本地头找 plist）。
- 产物：未签名 IPA，TrollStore 侧载。

## 7. 文件清单

| 文件 | 作用 |
|---|---|
| native/MuseAccountsApp.swift | @main 入口 |
| native/RootTabView.swift | 底部 Tab（消息/联系人/我）+ 对话全屏 |
| native/AccountListView.swift | 账号列表主屏、卡片、重命名 |
| native/ChatView.swift | 对话页顶栏 + WebView 挂载 |
| native/MuseWebView.swift | 每账号 WebView/数据存储/Cookie 同步 |
| native/AddAccountSheet.swift | 新增账号表单（名字/代理/时区/登录） |
| native/MetaLoginService.swift | 原生登录引擎 + Cookie 解析/校验 |
| native/AccountStore.swift | 账号 CRUD + 元数据持久化 |
| native/KeychainStore.swift | Cookie 的钥匙串存取 |
| native/ProxyConfig.swift | 代理解析/测速 |
| native/Models.swift | Account / LoginOutcome / StoredCookie 等 |
| native/Theme.swift | 颜色、头像、状态组件 |
| ios/Info.plist | 模板（__VERSION__/__BUILD__） |
| ios/Assets.xcassets | 图标（11 尺寸）、AccentColor、启动背景 |
| build.sh | 构建脚本 |
| .github/workflows/ios.yml | Actions 工作流 |
| tools/make_icons.py | 图标生成器 |
