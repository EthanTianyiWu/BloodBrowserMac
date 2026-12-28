## Hydrogen macOS v2.9.0

> Hydrogen — A lightweight, fast, clean, and thoughtfully designed browser with extra safety and comfort, built to please your heart.

---

### 中文

#### 新增功能
- **页面智能深色模式**：自动检测网页背景亮度，深色站点不二次反转，浅色网页转为舒适暖炭灰并保留图片/视频/SVG 原色（跳过 reCAPTCHA）。支持在设置与工具栏月亮/太阳图标一键切换。
- **内置广告图层与追踪屏蔽**：基于 WebKit 原生 `WKContentRuleList` 拦截主流广告与追踪域名，并隐藏常见广告图层。插件图标旁新增盾牌快捷开关。
- **默认开启 120Hz ProMotion 高刷支持**：开启 `drawsAsynchronously` 异步图层渲染并收紧交互动画（`0.24s`），设置页提供开关。
- **全新设置面板**：弃用迟钝的分组 Form，改为左侧导航 + 卡片式自定义设置界面（外观与流畅度 / 安全隐私与屏蔽 / 内核与更新），点击即时响应。
- **安全机制升级**：开启 Apple 安全浏览钓鱼防护（`isFraudulentWebsiteWarningEnabled`）、新增 **HTTPS-First** 自动升级（放行 `localhost` / `127.0.0.1` / `.local`）、拦截危险 `javascript:` / `vbscript:` 协议。
- **Release 自动附带更新日志**：GitHub Actions 自动读取 `RELEASE_NOTES.md` 发布中英双语版本说明。

#### Bug 修复
- **修复 Google 搜索界面老旧 & reCAPTCHA 无法通过**：补全真实 macOS Safari User-Agent（`Version/18.4 Safari/605.1.15`），并接入 `WKUIDelegate` 正常处理登录/验证弹窗，确保注入脚本仅作用于主框架不干扰验证码。

完整历史版本更新记录请见 [CHANGELOG.md](CHANGELOG.md)。

> **内核致谢**：底层内核基于 [context-dot-dev/blood-browser](https://github.com/context-dot-dev/blood-browser)（**MIT License**），是一款轻量级单文件（~26 MB）浏览器内核，欢迎前往原项目了解与引用。

---

### English

#### What's New
- **Smart Adaptive Dark Mode**: Detects page background luminance so dark sites are never double-inverted, while light pages shift to a comfortable warm charcoal while preserving images, videos, and SVGs (reCAPTCHA frames skipped). Toggle via Settings or the toolbar moon/sun button.
- **Built-in Ad & Tracker Blocker**: Uses native WebKit `WKContentRuleList` to block common ad and tracker domains and hide ad overlay layers. Added a shield quick-toggle right next to the extensions icon.
- **120Hz ProMotion Enabled by Default**: Turns on `drawsAsynchronously` layer rendering and snappier animations (`0.24s`), with a dedicated toggle in Settings.
- **Redesigned Fast Settings Panel**: Replaced the sluggish grouped Form with a crisp left-rail navigation + card-based layout (Appearance & Smoothness / Security, Privacy & Blocking / Engine & Updates) for instant response.
- **Hardened Security**: Enabled Apple Safe Browsing phishing protection (`isFraudulentWebsiteWarningEnabled`), added **HTTPS-First** auto-upgrade (exempting `localhost`, `127.0.0.1`, and `.local`), and blocked dangerous `javascript:` / `vbscript:` navigation schemes.
- **Automated Bilingual Release Notes**: GitHub Actions now reads `RELEASE_NOTES.md` to publish bilingual release notes automatically.

#### Bug Fixes
- **Fixed Legacy Google Search UI & reCAPTCHA Failures**: Restored an authentic macOS Safari User-Agent (`Version/18.4 Safari/605.1.15`), wired `WKUIDelegate` to handle login/verification popups properly, and scoped injected scripts to the main frame so verification widgets remain undisturbed.

See [CHANGELOG.md](CHANGELOG.md) for the full version history.

> **Engine Credit**: Powered by [context-dot-dev/blood-browser](https://github.com/context-dot-dev/blood-browser) (**MIT License**), a lightweight single-file (~26 MB) browser engine. Visit the upstream repository to learn more and cite it.
