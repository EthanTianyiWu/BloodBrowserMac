## Hydrogen macOS v3.0.0

> Hydrogen — A lightweight, fast, clean, and thoughtfully designed browser with extra safety and comfort, built to please your heart.

---

### 中文

#### 新增功能
- **静默智能分流（默认开启，可开关）**：去掉底部弹窗提示，遇到 Google 搜索、登录页、reCAPTCHA、Cloudflare 挑战及主流音视频网站（YouTube / Bilibili / Vimeo / Netflix / Twitch）自动在后台无感切至 WebKit 内核；可在「设置 → 安全、隐私与屏蔽」中开关。
- **随包内置最新 `blood-browser` 内核**：打包脚本与 GitHub Actions 发版时自动拉取上游 `context-dot-dev/blood-browser` 最新 macOS `arm64` 二进制并内置到 `Hydrogen.app/Contents/Resources/bin/blood-browser`，打开即用。
- **Blood 内核权限隔离沙盒**：`blood-browser` 子进程运行在独立缓存沙盒目录中（隔离 `HOME` / `TMPDIR` / 环境变量），不接触 macOS 钥匙串密码本与敏感登录 Cookie。

#### Bug 修复
- **修复工具栏重复的盾牌/月亮按钮**（侧栏与顶部栏均已精简为各 1 个）。
- **修复 DMG 文件名未随版本自动更新的问题**：`scripts/build_dmg.sh` 现自动读取 Git tag 或 `Info.plist` 版本号（本次输出 `Hydrogen-v3.0.0-arm64.dmg`）。

完整历史版本更新记录请见 [CHANGELOG.md](CHANGELOG.md)。

> **内核致谢**：底层内核基于 [context-dot-dev/blood-browser](https://github.com/context-dot-dev/blood-browser)（**MIT License**），是一款轻量级单文件（~26 MB）浏览器内核，欢迎前往原项目了解与引用。

---

### English

#### What's New
- **Silent Smart Engine Routing (On by default, toggleable)**: Removed the toast popup; Google Search, login flows, reCAPTCHA, Cloudflare challenges, and major video sites (YouTube, Bilibili, Vimeo, Netflix, Twitch) now silently route to WebKit in the background. Toggle anytime in Settings → Security, Privacy & Blocking.
- **Bundled Upstream `blood-browser` Engine**: `build_dmg.sh` and GitHub Actions automatically fetch the latest macOS `arm64` release of `context-dot-dev/blood-browser`, verify its Mach-O header, and bundle it directly inside `Hydrogen.app/Contents/Resources/bin/blood-browser`.
- **Sandboxed Blood Process Isolation**: Runs `blood-browser` subprocesses inside an isolated cache directory with stripped environment variables (`HOME`, `TMPDIR`, minimal `PATH`), keeping macOS Keychain passwords and login cookies strictly isolated.

#### Bug Fixes
- **Removed duplicate shield and moon toolbar icons** in both Sidebar and Top-tab layouts.
- **Fixed stale DMG release filenames**: `scripts/build_dmg.sh` now derives the filename dynamically from the Git tag or `Info.plist` (`Hydrogen-v3.0.0-arm64.dmg`).

See [CHANGELOG.md](CHANGELOG.md) for the full version history.

> **Engine Credit**: Powered by [context-dot-dev/blood-browser](https://github.com/context-dot-dev/blood-browser) (**MIT License**), a lightweight single-file (~26 MB) browser engine. Visit the upstream repository to learn more and cite it.
