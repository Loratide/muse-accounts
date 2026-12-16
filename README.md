# Muse多号

多账号管理 App for Meta Muse (muse.ai)，支持 iOS 15+（iPhone 12 Pro / iOS 16 可装）。

> 动机：叠号（ldjx7/multi-agent-account-manager）需要 iOS 17+ 才能多账号隔离，且它在 iOS 16 的 WKWebView 里登录页面的继续按钮点不亮、Cookie 导入也失败。本 App 用**原生邮箱密码登录**（不走网页登录页）+ 每账号独立的 WKWebView 数据存储，目标是在 iOS 15/16 上也能多号登录。

## v1 功能

- 邮箱密码登录（原生表单，不打开网页登录页）
- 粘贴 Cookie 登录（cookies.txt / JSON 数组，导入后会先校验）
- 账号列表、切换账号、跨启动保持登录、删除账号
- 每个账号独立的会话存储；登录 Cookie 只存本机钥匙串，密码不保存

不在 v1：额度看板、群聊、每账号代理（代理字段已保存，仅登录请求使用）、时区注入（时区字段已保存，仅存储）。

## 安装（未签名 IPA，TrollStore 侧载）

1. 从 GitHub Actions 的 Artifacts 下载 `MuseAccounts-ipa`（`MuseAccounts.ipa`）。
2. 用 TrollStore 安装（iOS 15/16 设备）。未签名，未越狱设备可用 TrollStore 的方式安装；不要用需要付费证书的渠道。
3. 打开 App → 点右上角「新增」→ 输入 Meta 账号邮箱和密码 → 创建并打开。

**先决条件：账号必须已设置 Meta 密码。** 只用「使用 Google 账号登录」注册的账号没有密码，请先在 Meta 账号中心（accountscenter.meta.com）设置密码再登录本 App。

## 先试什么

1. 添加一个账号：邮箱密码登录；如果 Meta 弹出“验证是你本人”，在 Safari 里完成验证后改用粘贴 Cookie 导入。
2. 切换到另一个账号，再切回来——会话应保持登录。
3. 杀掉 App 重开——账号应仍保持登录。

## 构建

GitHub Actions 自动构建（`main` 分支推送或手动触发）：

- Runner：`macos-15`，选 Xcode 时以 iPhoneOS SDK 与已装模拟器 runtime 匹配为准（通常是 Xcode 26.x），否则用默认 Xcode。
- 构建脚本：`./build.sh [版本] [构建号]`，产物 `MuseAccounts.ipa`。
- 最低系统版本硬性校验：`MinimumOSVersion` 必须为 `15.0`，否则构建失败。

本地无法构建（需要 macOS + Xcode；本仓库在 Linux VM 上开发，只做静态检查）。

## 诚实说明（已证明 vs 未证明）

- 已证明：项目结构、图标、构建脚本与工作流的静态检查（见下）；iOS 15 API 兼容性按规则逐项核对。
- 未证明（需在真机上验证）：原生登录流程是否能通过 Meta 当前的登录页（Meta 可能用 JS 驱动的登录/验证码）；Cookie 注入后 muse.ai 是否保持登录；iOS 15/16 上非持久化数据存储 + 钥匙串回注是否稳定。
- 如果原生登录被 Meta 的验证码/检查点挡住，App 会明确提示并引导改用粘贴 Cookie——不会假装成功。

## 代码结构

```
native/                 Swift 源码（全部平铺，swiftc 直接编译）
  MuseAccountsApp.swift   @main 入口
  RootTabView.swift       底部 Tab：消息 / 联系人 / 我
  AccountListView.swift   账号列表（主屏）+ 账号卡片 + 重命名
  ChatView.swift          对话页（顶栏 + 每账号 WebView）
  MuseWebView.swift       每账号 WKWebView + Cookie 同步
  AddAccountSheet.swift   新增账号（名字/代理/时区/登录方式）
  MetaLoginService.swift  原生 Meta 登录引擎（表单解析 + Cookie）
  AccountStore.swift      账号元数据（UserDefaults）+ 会话管理
  KeychainStore.swift     会话 Cookie 的钥匙串存取
  ProxyConfig.swift       代理解析 + 测速
  Models.swift / Theme.swift
ios/                    Info.plist（模板）+ Assets.xcassets（图标）
build.sh                macOS 上的构建脚本（swiftc + actool + 打包 IPA）
.github/workflows/ios.yml   GitHub Actions 构建工作流
tools/make_icons.py     图标生成器（纯标准库）
```

许可证：MIT（本仓库代码为全新编写；界面布局参考了叠号的移动端样式，未复制其源码）。
