# Changelog

All notable changes to **Hydrogen** (macOS, powered by the BloodBrowser kernel) are documented in this file.

## [2.9.0] - 2026-12-28
### Added
- **Smart Adaptive Dark Mode**: Detects page background luminance before styling so dark sites are never double-inverted; converts light pages to low-contrast warm charcoal while protecting images, videos, canvas, and SVG colors (skips reCAPTCHA iframes). Toggle in Settings or the toolbar Moon/Sun icon.
- **Built-in Ad & Tracker Layer Blocker**: Native WebKit `WKContentRuleList` network blocking for major ad/tracker domains plus cosmetic ad container CSS hiding. Accessible via the **Shield** icon right next to Extensions in both Sidebar and Top-Tabs layouts.
- **120Hz ProMotion Support**: Enabled by default (`drawsAsynchronously` hardware rendering hints + snappier `0.24s` transitions) with a Settings toggle.
- **Redesigned Settings Panel**: Replaced sluggish grouped `Form` with a fast left-rail + card-based SwiftUI Settings interface (外观与流畅度 / 安全隐私与屏蔽 / 内核与更新).
- **Enhanced Security Hardening**: Enabled Apple Safe Browsing phishing/malware warning (`isFraudulentWebsiteWarningEnabled`), **HTTPS-First** automatic upgrade (exempts `localhost`, `127.0.0.1`, `.local`), and blocked dangerous `javascript:` / `vbscript:` navigation schemes.
- **Automated Release Notes**: GitHub Actions now attaches structured release notes from `RELEASE_NOTES.md` / `CHANGELOG.md` directly to every Release.

### Fixed
- **Google Search Legacy UI & reCAPTCHA Failure**: Replaced bare `WKWebView` User-Agent with an authentic macOS Safari User-Agent (`Version/18.4 Safari/605.1.15`) and wired `WKUIDelegate` popup handling so Google serves its modern UI and stops misclassifying Hydrogen as a bot.

## [2.8.0] - 2026-12-28
### Added
- **Chrome / WebExtensions Compatibility Layer**: Direct `.crx` (CRX2/CRX3 header stripping) and `.zip` archive installation, lightweight `chrome.*` / `browser.*` API polyfill (`runtime`, `storage.local/sync/session`, `i18n`, `extension`), and popup UI rendering (`action.default_popup` / `browser_action.default_popup`).
- **Install Web Page as Standalone macOS App**: One-click `WebAppInstaller` creates a standalone `~/Applications/<AppName>.app` bundle with a generated minimal rounded-square `.icns` icon and launcher script wired to Hydrogen's `onOpenURL`. Available in the Omnibox, menu bar (`⌘⇧I`), and Bookmarks sheet.

## [2.7.0] - 2026-12-28
### Added
- **Improved Extension Installer**: Automatically searches one nested directory level for `manifest.json` and supports standalone `.js` / `.user.js` / `.css` script installation directly from the file picker.

### Fixed
- **Sharp Square Dock Icon**: Masked both Light and Dark app icons to Apple HIG's native `824×824` continuous squircle grid inside a transparent `1024×1024` canvas with subtle drop shadow and hairline edge so Hydrogen matches Safari/Chrome/Outlook proportions in the macOS Dock.

## [2.6.0] - 2026-12-28
### Added
- **Automatic Password Save Detection**: Monitors form `submit`, password `Enter`, and `blur` events (SPA-friendly) and displays a non-blocking top-right Liquid Glass save prompt when new or changed credentials are entered.
- **HTTPS-Only Domain Autofill**: Automatically fills matching saved credentials (exact domain or subdomain) on `https://`, `localhost`, and `127.0.0.1` pages using React/Vue-compatible native value setters and JSON-safe escaping.

## [2.5.0] - 2026-12-28
### Added
- **Smart Collapsing Chrome Bubble**: Automatically collapses the Top Tabs bar (to top-left corner, clearing traffic lights) or Arc Sidebar (to bottom-left corner) when scrolling down or clicking deep inside a page. Hovering briefly (`0.18s`) springs the chrome back and smoothly shifts the canvas away.
- **Triple Non-Blocking Text Dodge**: Automatically fades to `28%` opacity when text or interactive elements sit beneath the bubble, supports dragging aside, and offers a right-click **临时贴边隐藏** option.

## [2.4.0] - 2026-12-28
### Added
- **Renamed Browser to Hydrogen**: Updated app bundle, window title, menu bar, start page, and DMG output to `Hydrogen` while keeping the underlying `BloodBrowser` kernel and preserving existing data/Keychain IDs for seamless migration.
- **Adaptive Light / Dark macOS App Icon**: Added `AppearanceIconManager` with matched Light (`#F5F6F8`) and Dark (`#1C1E22`) geometric icons that switch live with macOS system appearance.

### Fixed
- **Missing Utility Icons in Top-Tabs Mode**: Added Bookmarks, History, Password Vault, Extensions, and Settings buttons to the right side of the top tabs bar (and kept quick Settings/Vault buttons when the sidebar is collapsed).

## [2.3.0] - 2026-12-28
### Added
- **Persistent Cookies, Cache & Session Restore**: Switched to `WKWebsiteDataStore.default()` with a one-click clear button, and persisted open tabs + active tab across restarts.
- **Encrypted Keychain Password Vault**: Added `PasswordVaultService` storing passwords exclusively in macOS Login Keychain (`kSecAttrAccessibleWhenUnlockedThisDeviceOnly`) with `0600` metadata index.
- **Search Engine Dropdown & Custom Template**: Switched default search engine to Google with persisted dropdown presets (`Google`, `DuckDuckGo`, `Bing`, `百度`, `自定义`).
- **Kernel Update Progress Bar & Auto-Restart**: Added real download progress delegate (percentage + MB detail), Mach-O binary verification, SHA-256 short digest, quarantine removal, and automatic backend restart after updates.
- **Security Hardening**: Enabled strict ATS (`NSAllowsArbitraryLoads: false`, `NSAllowsLocalNetworking: true`), disabled `javaScriptCanOpenWindowsAutomatically` and `allowFileAccessFromFileURLs`, and added HTTPS lock / HTTP warning badges in the Omnibox.

## [2.2.0] - 2026-12-28
### Added
- **Floating Canvas Editorial UI**: Redesigned shell inspired by Arc and `driceroland/Search` with vibrancy sidebar, inset floating canvas, pinned tab grid, and refined start page.

### Fixed
- **BloodBrowser Kernel `.gz` Decompression (`exec format error`)**: Fixed updater to recognize and gunzip single-file gzipped macOS release assets (`0x1f 0x8b`).
- **GitHub Actions Build Script Permission Denied**: Updated workflow to execute `bash scripts/build_dmg.sh` and fixed DMG filename alignment.

## [2.1.0] - 2026-12-27
### Added
- Initial macOS SwiftUI + BloodBrowser dual-engine GUI (`Blood` / `WebKit`), start page favorites, reading mode, HTML viewer, bookmarks, history, unpacked extension injection, and configurable GitHub release update checks.
