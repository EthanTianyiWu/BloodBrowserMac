import WebKit
import SwiftUI
import AppKit

// MARK: - 设置与 GitHub 自动更新（含搜索下拉菜单 + 缓存清理 + 更新进度条）
struct SettingsSheetView: View {
    @EnvironmentObject var store: BrowserStore
    @Environment(\.dismiss) var dismiss
    @State private var cacheCleared = false
    @State private var selectedSection = 0

    var body: some View {
        HStack(spacing: 0) {
            // Crisp left navigation rail
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 7) {
                    Circle().fill(Color(red: 0.88, green: 0.31, blue: 0.24)).frame(width: 8, height: 8)
                    Text("Hydrogen 设置")
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                }
                .padding(.horizontal, 12)
                .padding(.top, 18)
                .padding(.bottom, 12)

                settingsNavButton(index: 0, icon: "slider.horizontal.3", title: "外观与流畅度")
                settingsNavButton(index: 1, icon: "lock.shield", title: "安全、隐私与屏蔽")
                settingsNavButton(index: 2, icon: "arrow.triangle.2.circlepath", title: "内核与更新")

                Spacer()

                VStack(alignment: .leading, spacing: 4) {
                    Text("Lightweight, fast, clean, and thoughtfully designed — built to please your heart.")
                        .font(.system(size: 10))
                        .foregroundColor(.secondary.opacity(0.85))
                        .lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("v3.0.0 · macOS")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(.secondary)
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 14)
            }
            .frame(width: 168)
            .background(Color.primary.opacity(0.035))

            Divider()

            VStack(spacing: 0) {
                HStack {
                    Text(selectedSection == 0 ? "外观与流畅度" : (selectedSection == 1 ? "安全、隐私与屏蔽" : "BloodBrowser 内核与更新"))
                        .font(.system(size: 15, weight: .semibold))
                    Spacer()
                    Button("完成") { dismiss() }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.regular)
                        .keyboardShortcut(.defaultAction)
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 14)

                Divider()

                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        if selectedSection == 0 {
                            settingsCard("标签栏与交互") {
                                Picker("标签栏布局", selection: $store.layoutStyle) {
                                    ForEach(TabLayoutStyle.allCases) { style in
                                        Text(style.label).tag(style)
                                    }
                                }
                                .pickerStyle(.segmented)
                                Toggle("阅读下滑时自动微缩状态栏为角落气泡", isOn: $store.autoCollapseChrome)
                                Toggle("120Hz ProMotion 高刷新率顺滑渲染（默认开启）", isOn: $store.highRefreshRateEnabled)
                                Toggle("页面智能深色模式（保留图片原色，避免二次反转）", isOn: $store.smartDarkMode)
                            }

                            settingsCard("默认搜索引擎") {
                                Picker("搜索引擎", selection: $store.searchEnginePreset) {
                                    ForEach(SearchEnginePreset.allCases) { preset in
                                        Text(preset.label).tag(preset)
                                    }
                                }
                                .pickerStyle(.menu)

                                if store.searchEnginePreset == .custom {
                                    TextField("自定义搜索地址（用 %s 代替关键词）", text: $store.customSearchTemplate)
                                        .textFieldStyle(.roundedBorder)
                                } else {
                                    Text(store.effectiveSearchTemplate)
                                        .font(.system(size: 11, design: .monospaced))
                                        .foregroundColor(.secondary)
                                }
                            }
                        } else if selectedSection == 1 {
                            settingsCard("安全防护机制") {
                                Toggle("静默智能分流（遇到登录/验证/音视频后台切至 WebKit）", isOn: $store.silentEngineRouting)
                                Toggle("内置广告图层与追踪器屏蔽（WebKit 原生拦截）", isOn: $store.adBlockEnabled)
                                Toggle("HTTPS-First 自动升级（外部 HTTP 自动升为加密）", isOn: $store.httpsOnlyMode)
                                Text("已启用：Apple 安全浏览钓鱼防护、禁止危险 javascript:/vbscript: 协议跳转、禁止跨文件访问、真实 Safari UA 防止误判机器人。")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }

                            settingsCard("Cookie、缓存与加密密码本") {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("加密密码本（macOS 登录钥匙串）").font(.system(size: 13, weight: .medium))
                                        Text("已安全保存 \(store.vault.credentials.count) 条账号密码").font(.caption).foregroundColor(.secondary)
                                    }
                                    Spacer()
                                    Button("打开密码本") {
                                        store.showSettingsSheet = false
                                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                                            store.showPasswordsPanel = true
                                        }
                                    }
                                    .buttonStyle(.bordered)
                                }

                                Divider()

                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("网站 Cookie 与缓存").font(.system(size: 13, weight: .medium))
                                        Text("默认持久化保存，重启浏览器不会掉登录").font(.caption).foregroundColor(.secondary)
                                    }
                                    Spacer()
                                    Button(cacheCleared ? "已清理" : "一键清理", role: .destructive) {
                                        store.clearCookiesAndCache { cacheCleared = true }
                                    }
                                    .buttonStyle(.bordered)
                                }
                            }
                        } else {
                            settingsCard("BloodBrowser 内核状态") {
                                LabeledContent("当前版本", value: store.updater.installedReleaseTag.isEmpty ? store.engine.installedVersion : store.updater.installedReleaseTag)
                                LabeledContent("运行状态", value: store.engine.isRunning ? "运行中 (\(store.engine.baseURL))" : "未启动 / 按需调用")
                                HStack(spacing: 10) {
                                    Button("重启内核") { store.engine.restartDaemon() }
                                        .buttonStyle(.borderedProminent)
                                    Button("停止内核") { store.engine.stopDaemon() }
                                        .buttonStyle(.bordered)
                                }
                            }

                            settingsCard("GitHub 自动更新 (context-dot-dev/blood-browser)") {
                                Picker("检查频率", selection: Binding(
                                    get: { store.updater.frequency },
                                    set: { store.updater.frequency = $0 }
                                )) {
                                    ForEach(UpdateFrequency.allCases) { freq in
                                        Text(freq.label).tag(freq)
                                    }
                                }
                                Toggle("有新版本时自动下载、校验并重启内核", isOn: Binding(
                                    get: { store.updater.autoInstall },
                                    set: { store.updater.autoInstall = $0 }
                                ))
                                LabeledContent("上次检查", value: store.updater.lastCheckDate?.formatted() ?? "从未")
                                LabeledContent("远端最新", value: store.updater.latestVersion)

                                if store.updater.isDownloading || store.updater.downloadProgress > 0 {
                                    ProgressView(value: store.updater.downloadProgress).progressViewStyle(.linear)
                                    if !store.updater.downloadDetail.isEmpty {
                                        Text(store.updater.downloadDetail).font(.caption2).foregroundColor(.secondary)
                                    }
                                }
                                Text(store.updater.statusMessage).font(.caption).foregroundColor(.secondary)

                                HStack(spacing: 10) {
                                    Button(store.updater.isChecking ? "正在检查…" : "立即检查更新") {
                                        Task { await store.updater.checkForUpdates(engine: store.engine, allowAutoInstall: false) }
                                    }
                                    .buttonStyle(.bordered)
                                    .disabled(store.updater.isChecking || store.updater.isDownloading)

                                    if let release = store.updater.availableRelease {
                                        Button(store.updater.isDownloading ? "正在更新…" : "下载更新至 \(release.tagName)") {
                                            Task { await store.updater.installRelease(release, engine: store.engine) }
                                        }
                                        .buttonStyle(.borderedProminent)
                                        .disabled(store.updater.isDownloading)
                                    }
                                }
                            }
                        }
                    }
                    .padding(20)
                }
            }
        }
        .frame(width: 660, height: 480)
    }

    @ViewBuilder
    private func settingsNavButton(index: Int, icon: String, title: String) -> some View {
        Button {
            selectedSection = index
        } label: {
            HStack(spacing: 9) {
                Image(systemName: icon)
                    .font(.system(size: 13))
                    .frame(width: 18)
                Text(title)
                    .font(.system(size: 13, weight: selectedSection == index ? .semibold : .regular))
                Spacer()
            }
            .foregroundColor(selectedSection == index ? .primary : .secondary)
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(selectedSection == index ? Color.primary.opacity(0.09) : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 8)
    }

    @ViewBuilder
    private func settingsCard<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(.secondary)
            VStack(alignment: .leading, spacing: 10) {
                content()
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(nsColor: .controlBackgroundColor).opacity(0.75), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(Color.primary.opacity(0.08), lineWidth: 0.7)
            )
        }
    }
}

// MARK: - 加密密码本（macOS Login Keychain）
struct PasswordsSheetView: View {
    @EnvironmentObject var store: BrowserStore
    @Environment(\.dismiss) var dismiss
    @State private var domain = ""
    @State private var username = ""
    @State private var password = ""
    @State private var revealedID: UUID?
    @State private var errorText: String?

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Label("加密密码本（Keychain）", systemImage: "lock.shield")
                    .font(.headline)
                Spacer()
                Button("完成") { dismiss() }
            }
            .padding()
            Divider()

            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    TextField("网站域名（如 github.com）", text: $domain)
                    TextField("用户名 / 邮箱", text: $username)
                    SecureField("密码", text: $password)
                    Button("加密保存") {
                        do {
                            try store.vault.saveCredential(domain: domain, username: username, password: password)
                            domain = ""; username = ""; password = ""; errorText = nil
                        } catch {
                            errorText = error.localizedDescription
                        }
                    }
                    .buttonStyle(.borderedProminent)
                }
                if let err = errorText {
                    Text(err).font(.caption).foregroundColor(.red)
                }
                Text("密码经由 macOS 系统钥匙串硬件级加密保护（仅本机解锁时可读），绝不以明文落盘。")
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }
            .padding()

            Divider()

            if store.vault.credentials.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "key")
                        .font(.system(size: 30, weight: .light))
                        .foregroundColor(.secondary)
                    Text("尚未保存账号密码")
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(store.vault.credentials) { item in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.domain).font(.system(size: 13.5, weight: .semibold))
                                Text(item.username).font(.caption).foregroundColor(.secondary)
                                if revealedID == item.id, let pwd = store.vault.readPassword(for: item) {
                                    Text(pwd)
                                        .font(.system(size: 12, design: .monospaced))
                                        .foregroundColor(.primary)
                                        .textSelection(.enabled)
                                }
                            }
                            Spacer()
                            Button(revealedID == item.id ? "隐藏" : "显示") {
                                revealedID = (revealedID == item.id) ? nil : item.id
                            }
                            Button("复制") {
                                if let pwd = store.vault.readPassword(for: item) {
                                    NSPasteboard.general.clearContents()
                                    NSPasteboard.general.setString(pwd, forType: .string)
                                }
                            }
                            Button(role: .destructive) {
                                store.vault.deleteCredential(item)
                            } label: {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(.borderless)
                        }
                        .padding(.vertical, 3)
                    }
                }
            }
        }
        .frame(width: 600, height: 420)
    }
}

// MARK: - 插件管理
struct ExtensionsSheetView: View {
    @EnvironmentObject var store: BrowserStore
    @Environment(\.dismiss) var dismiss
    @State private var errorMessage: String?

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("插件管理").font(.headline)
                Spacer()
                Button("安装插件 / 脚本…") { pickExtensionFolder() }
                Button("关闭") { dismiss() }
            }
            .padding()
            Divider()

            if let err = errorMessage {
                Text(err).font(.caption).foregroundColor(.red).padding(8)
            }

            if store.extensions.extensions.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "puzzlepiece.extension").font(.system(size: 32)).foregroundColor(.secondary)
                    Text("尚未安装插件").font(.headline)
                    Text("支持：① Chrome .crx / .zip 扩展包直装；② 含 manifest.json 的已解压文件夹；③ 单个 .js / .user.js / .css 脚本。\n已内置轻量 chrome.* / browser.* API 与弹窗 UI 兼容层；仅必须依赖 Chromium 内核特权接口（如 webRequest 拦截 / 常驻 Service Worker）的扩展除外。")
                        .font(.caption).foregroundColor(.secondary).multilineTextAlignment(.center).frame(maxWidth: 340)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(store.extensions.extensions) { ext in
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Text("\(ext.name) v\(ext.version)").font(.headline)
                                Text(ext.description).font(.caption).foregroundColor(.secondary)
                            }
                            Spacer()
                            if ext.popupFile != nil {
                                Button("弹窗") {
                                    store.showExtensionsPanel = false
                                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                                        store.activePopupExtension = ext
                                    }
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }
                            Toggle("", isOn: Binding(get: { ext.isEnabled }, set: { _ in store.extensions.toggleExtension(ext.id) }))
                                .labelsHidden()
                            Button(role: .destructive) { store.extensions.removeExtension(ext.id) } label: {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(.borderless)
                        }
                        .padding(.vertical, 4)
                    }
                }
            }
        }
        .frame(width: 520, height: 380)
    }

    private func pickExtensionFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = false
        panel.prompt = "安装插件"
        if panel.runModal() == .OK, let url = panel.url {
            do {
                try store.extensions.installExtension(from: url)
                errorMessage = nil
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}

// MARK: - 书签
struct BookmarksSheetView: View {
    @EnvironmentObject var store: BrowserStore
    @Environment(\.dismiss) var dismiss

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("收藏夹").font(.headline)
                Spacer()
                Button("收藏当前页") { store.addBookmarkForActiveTab() }
                Button("关闭") { dismiss() }
            }
            .padding()
            Divider()
            List {
                ForEach(store.bookmarks) { item in
                    HStack {
                        VStack(alignment: .leading) {
                            Text(item.title).font(.system(size: 13, weight: .medium))
                            Text(item.url).font(.caption).foregroundColor(.secondary)
                        }
                        Spacer()
                        Button("装为应用") {
                            store.installWebApp(title: item.title, urlString: item.url)
                        }
                        .controlSize(.small)
                        Button("打开") {
                            store.navigateActiveTab(input: item.url)
                            dismiss()
                        }
                        Button(role: .destructive) { store.removeBookmark(item.id) } label: {
                            Image(systemName: "trash")
                        }
                        .buttonStyle(.borderless)
                    }
                }
            }
        }
        .frame(width: 500, height: 380)
    }
}

// MARK: - 历史记录
struct HistorySheetView: View {
    @EnvironmentObject var store: BrowserStore
    @Environment(\.dismiss) var dismiss

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("历史记录").font(.headline)
                Spacer()
                Button("清空历史") { store.clearHistory() }
                Button("关闭") { dismiss() }
            }
            .padding()
            Divider()
            List {
                ForEach(store.history) { entry in
                    HStack {
                        VStack(alignment: .leading) {
                            Text(entry.title).font(.system(size: 13, weight: .medium))
                            Text(entry.url).font(.caption).foregroundColor(.secondary)
                        }
                        Spacer()
                        Text(entry.visitedAt.formatted(date: .omitted, time: .shortened))
                            .font(.caption2).foregroundColor(.secondary)
                        Button("打开") {
                            store.navigateActiveTab(input: entry.url)
                            dismiss()
                        }
                    }
                }
            }
        }
        .frame(width: 520, height: 380)
    }
}

// MARK: - 快速切换标签页 (⌘K)
struct QuickSwitcherView: View {
    @EnvironmentObject var store: BrowserStore
    @Environment(\.dismiss) var dismiss
    @State private var query = ""

    var filtered: [BrowserTab] {
        guard !query.isEmpty else { return store.tabs }
        return store.tabs.filter {
            $0.title.localizedCaseInsensitiveContains(query) || $0.urlString.localizedCaseInsensitiveContains(query)
        }
    }

    var body: some View {
        VStack(spacing: 8) {
            TextField("快速跳转标签页…", text: $query)
                .textFieldStyle(.roundedBorder)
                .padding(.horizontal)
                .padding(.top)
            List(filtered) { tab in
                HStack {
                    Text(tab.title).font(.system(size: 13, weight: .medium))
                    Spacer()
                    Text(tab.urlString).font(.caption).foregroundColor(.secondary).lineLimit(1)
                }
                .contentShape(Rectangle())
                .onTapGesture {
                    store.selectTab(tab.id)
                    dismiss()
                }
            }
        }
        .frame(width: 460, height: 300)
    }
}


// MARK: - 扩展弹出菜单 UI（渲染 action.default_popup / browser_action.default_popup）
struct ExtensionPopupSheetView: View {
    let ext: BrowserExtension
    @Environment(\.dismiss) var dismiss

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Label(ext.name, systemImage: "puzzlepiece.extension")
                    .font(.headline)
                Spacer()
                Button("关闭") { dismiss() }
            }
            .padding()
            Divider()
            if let popupRel = ext.popupFile {
                let popupURL = URL(fileURLWithPath: ext.folderPath).appendingPathComponent(popupRel)
                let readAccess = URL(fileURLWithPath: ext.folderPath)
                ExtensionPopupWebView(popupURL: popupURL, readAccessURL: readAccess, ext: ext)
                    .frame(minWidth: 360, minHeight: 420)
            } else {
                Text("未找到弹窗页面").foregroundColor(.secondary).padding()
            }
        }
        .frame(width: 400, height: 480)
    }
}

struct ExtensionPopupWebView: NSViewRepresentable {
    let popupURL: URL
    let readAccessURL: URL
    let ext: BrowserExtension

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        let ucc = WKUserContentController()
        let shim = ExtensionManager.makeChromePolyfill(extID: ext.id, extName: ext.name, extVersion: ext.version)
        ucc.addUserScript(WKUserScript(source: shim, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        config.userContentController = ucc
        let wv = WKWebView(frame: .zero, configuration: config)
        wv.loadFileURL(popupURL, allowingReadAccessTo: readAccessURL)
        return wv
    }

    func updateNSView(_ nsView: WKWebView, context: Context) {}
}
