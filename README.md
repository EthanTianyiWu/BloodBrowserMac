# Hydrogen (macOS Apple Silicon) ([中文](README_CN.md))

> Hydrogen — A lightweight, fast, clean, and thoughtfully designed browser with extra safety and comfort, built to please your heart.

一款遵循苹果极简设计哲学、灵感源自 [driceroland/Search](https://github.com/driceroland/Search) 与 Chrome 的原生 macOS SwiftUI 浏览器外壳，以 [context-dot-dev/blood-browser](https://github.com/context-dot-dev/blood-browser) 作为核心后端引擎。

## 核心功能

1. **双引擎切换（⌘⇧E）**
   - **Blood 引擎（默认）**：管理本地 `blood-browser`（26 MB 单文件），调用其 HTML/JS 渲染结果，支持快速切换 **渲染视图 / 阅读模式 (⌘⇧R) / DOM 源码**。
   - **WebKit 原生兜底**：遇到需要音视频播放、通行密钥（Passkey）或强反爬校验的站点，一键切换当前标签页至 macOS 系统 WebKit。
2. **极简苹果原生界面**
   - 支持 **左侧边栏（Search 风格，默认）** 与 **顶部标签栏（Chrome 风格）** 自由切换。
   - 统一地址/搜索栏（Omnibox）、固定标签页、快速切换面板（`⌘K`）、书签（`⌘⇧B`）、历史记录（`⌘Y`）。
3. **GitHub 后端自动更新**
   - 在「设置与后端更新（`⌘,`）」中可配置检查频率：**每天检查一次 / 每周检查一次 / 仅手动检查**。
   - 自动请求 `context-dot-dev/blood-browser` GitHub Releases API，下载 macOS `arm64` 版本，自动解压、赋予执行权限、移除 quarantine 属性并重启后端进程。
4. **插件管理（Manifest V3 风格）**
   - 点击工具栏拼图图标「插件管理」→「加载已解压插件…」，选择包含 `manifest.json` 的目录即可注入自定义 CSS/JS。
   - 仓库内附带示例插件：`SampleExtensions/dark-reader-lite/`。

## 一键打包成 `.app` / `.dmg`

> 前提：需要在 **Apple Silicon Mac** 上执行（系统需安装 Xcode Command Line Tools：`xcode-select --install`）。

```bash
chmod +x scripts/build_dmg.sh
./scripts/build_dmg.sh
```

执行完成后会生成：
- `dist/BloodBrowser.app`（可直接拖入「应用程序」）
- `dist/BloodBrowser-arm64.dmg`（可直接分发或双击安装）

你也可以将本项目推送到自己的 GitHub 仓库，Actions 会自动在 `macos-15` Runner 上运行 `.github/workflows/build-macos-dmg.yml` 并生成可下载的 `BloodBrowser-arm64.dmg` 构件。

## 安全与已知限制提示

- `context-dot-dev/blood-browser` 目前仍处于早期阶段，官方明确提醒尚未经过安全审计、暂不支持音视频播放、且不会隐藏爬虫标识。因此本项目内置了 **WebKit 原生切换**，日常敏感登录与视频网站建议切至 WebKit 模式。

## 内核与开源致谢 / Engine & Credits

- **BloodBrowser 内核**：本项目基于 [context-dot-dev/blood-browser](https://github.com/context-dot-dev/blood-browser) 驱动。`blood-browser` 是一款轻量单文件（约 26 MB）无头浏览器内核，使用 Blood 语言编写，采用 **MIT License** 开源。如需了解内核源码、架构或独立使用，请访问其 [GitHub 仓库](https://github.com/context-dot-dev/blood-browser)。
- **Upstream Engine**: Hydrogen is powered by [context-dot-dev/blood-browser](https://github.com/context-dot-dev/blood-browser), a lightweight single-file (~26 MB) headless browser engine written in Blood and released under the **MIT License**. Please refer to the upstream repository for engine source code and documentation.
