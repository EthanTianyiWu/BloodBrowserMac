#!/usr/bin/env bash
set -euo pipefail

# Backfill bilingual (ZH/EN) release notes for historical GitHub Releases via gh CLI.
if ! command -v gh >/dev/null 2>&1; then
  echo "请先安装 GitHub CLI / Please install GitHub CLI first: brew install gh && gh auth login"
  exit 1
fi

REPO="EthanTianyiWu/HydrogenMac"

update_release() {
  local tag="$1"
  local notes="$2"
  if gh release view "$tag" -R "$REPO" >/dev/null 2>&1; then
    echo "==> 更新 Release / Updating Release: $tag"
    gh release edit "$tag" -R "$REPO" --notes "$notes"
  else
    echo "⏭ 跳过不存在的 tag / Skipping missing tag: $tag"
  fi
}

update_release "v2.2.0" "## BloodBrowser macOS v2.2.0

### 中文
#### 新增功能
- 全新悬浮画布极简 UI（灵感来自 Arc 与 driceroland/Search），半透明毛玻璃侧边栏、固定标签网格与精简起始页。

#### Bug 修复
- 修复 BloodBrowser 内核单文件 .gz 压缩包未解压导致的 exec format error。
- 修复 GitHub Actions 调用 build_dmg.sh 时的 Permission denied 问题。

---

### English
#### What's New
- New floating-canvas minimal UI inspired by Arc and driceroland/Search, with translucent frosted sidebar, pinned-tab grid, and clean start page.

#### Bug Fixes
- Fixed exec format error caused by BloodBrowser's single-file .gz release binary not being extracted before execution.
- Fixed Permission denied when GitHub Actions invoked build_dmg.sh."

update_release "v2.3.0" "## BloodBrowser macOS v2.3.0

### 中文
#### 新增功能
- Cookie、缓存与标签页会话持久化（WKWebsiteDataStore.default + 一键清理按钮）。
- 新增 macOS Login Keychain 硬件级加密密码本（PasswordVaultService），绝不以明文落盘。
- 搜索引擎下拉菜单（Google / DuckDuckGo / Bing / 百度 / 自定义）并默认切换为 Google，重启不丢失。
- 内核更新真实进度条（百分比 + MB 详情）、Mach-O 校验、SHA-256 指纹与更新后自动重启内核。
- 安全加固：启用严格 ATS（仅放行本地网络），关闭自动弹窗与跨文件访问，地址栏显示 HTTPS 锁 / HTTP 警告标。

---

### English
#### What's New
- Persistent cookies, cache, and tab sessions via WKWebsiteDataStore.default with a one-click clear button.
- Hardware-backed macOS Login Keychain password vault (PasswordVaultService) with zero plaintext on disk.
- Search engine dropdown preset (Google / DuckDuckGo / Bing / Baidu / Custom), defaulting to Google and persisted across restarts.
- Real-time engine update progress bar (percentage + MB details), Mach-O verification, SHA-256 fingerprint display, and automatic engine restart.
- Security hardening: strict ATS (local networking only), automatic popups and cross-file access disabled, and HTTPS lock / HTTP warning indicators in the address bar."

update_release "v2.4.0" "## Hydrogen macOS v2.4.0

### 中文
#### 新增功能
- 浏览器正式更名为 **Hydrogen**（底层内核维持 BloodBrowser，保留原有钥匙串与数据目录无缝迁移）。
- 新增深浅色自适应 Dock 图标（AppearanceIconManager），随 macOS 系统外观实时切换。

#### Bug 修复
- 修复「标签页在上方」模式下找不到收藏、历史、密码本、插件与设置图标入口的问题。

---

### English
#### What's New
- Officially rebranded the browser to **Hydrogen** (retaining BloodBrowser as the underlying engine and preserving existing Keychain/data identifiers for seamless migration).
- Added adaptive Light/Dark Dock icon switching (AppearanceIconManager) synced to macOS appearance in real time.

#### Bug Fixes
- Fixed missing toolbar access to Bookmarks, History, Password Vault, Extensions, and Settings when using the top-tab layout."

update_release "v2.5.0" "## Hydrogen macOS v2.5.0

### 中文
#### 新增功能
- 智能微缩状态栏：下滑或深挖页面时自动收起为 Liquid Glass 角落气泡（顶部模式左上角、Arc 侧边栏模式左下角），轻放鼠标 0.18s 弹回并自动收缩页面。
- 三重不挡文字避让：下方有内容时自动降至 28% 透明度、支持拖动移开、右键支持临时贴边隐藏。

---

### English
#### What's New
- Smart collapsing chrome: automatically tucks into a Liquid Glass corner bubble while scrolling or browsing deeper (top-left in top-tab mode, bottom-left in sidebar mode), expanding smoothly after a 0.18s hover and reflowing the page.
- Triple non-blocking text dodge: fades to 28% opacity over content, supports dragging away, and offers right-click temporary edge tuck."

update_release "v2.6.0" "## Hydrogen macOS v2.6.0

### 中文
#### 新增功能
- 自动检测网页密码输入（兼容 submit / Enter / blur 与 SPA 登录页）并弹出右上角非阻塞保存提示。
- 新增 HTTPS / localhost 限定域名自动填充（支持子域名匹配与 React/Vue 原生 setter）。

---

### English
#### What's New
- Automatic password input detection (supporting submit / Enter / blur and SPA logins) with a non-blocking top-right save prompt.
- Domain-scoped autofill restricted to HTTPS / localhost, with subdomain matching and native React/Vue value setters."

update_release "v2.7.0" "## Hydrogen macOS v2.7.0

### 中文
#### 新增功能
- 升级插件管理器：支持一层嵌套文件夹自动识别 manifest.json，支持直接选择单个 .js / .user.js / .css 脚本安装。

#### Bug 修复
- 修复软件打开后 Dock 图标变成尖锐直角方块的问题：按 macOS HIG 规范将浅色与深色图标裁为 824x824 连续圆角矩形（Squircle）+ 100px 透明留白与轻微阴影。

---

### English
#### What's New
- Improved Extension Manager: auto-detects manifest.json one folder deep and supports installing standalone .js / .user.js / .css user scripts directly.

#### Bug Fixes
- Fixed the sharp-cornered square Dock icon bug on launch by re-masking both Light and Dark icons to the macOS HIG 824x824 squircle inside a 1024x1024 transparent canvas with 100px margins and subtle shadow."

update_release "v2.8.0" "## Hydrogen macOS v2.8.0

### 中文
#### 新增功能
- Chrome / WebExtensions 轻量兼容层：支持 .crx (CRX2/CRX3) 与 .zip 直装、内置 chrome.* / browser.* API polyfill（runtime / storage / i18n）及弹出菜单 UI 渲染。
- 新增「将网页安装为独立桌面 App」（~/Applications/<Name>.app），可从地址栏、菜单栏（⌘⇧I）与收藏夹一键创建。

---

### English
#### What's New
- Lightweight Chrome / WebExtensions compatibility layer: direct .crx (CRX2/CRX3) and .zip installation, built-in chrome.* / browser.* polyfills (runtime / storage / i18n), and extension popup UI rendering.
- Added standalone Web App installation (~/Applications/<Name>.app) accessible from the address bar, menu bar (⌘⇧I), and bookmarks."

update_release "v2.9.0" "$(cat RELEASE_NOTES.md)"

echo "✅ 历史版本双语更新内容补齐完成！ / Bilingual release notes backfilled successfully!"
