import WebKit
import SwiftUI
import AppKit

// MARK: - 设置与 GitHub 自动更新（含搜索下拉菜单 + 缓存清理 + 更新进度条）
struct SettingsSheetView: View {
    @EnvironmentObject var store: BrowserStore
    @Environment(\.dismiss) var dismiss
    @State private var cacheCleared = false

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("设置、安全与后端更新")
                    .font(.headline)
                Spacer()
                Button("完成") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
            .padding()

            Divider()

            Form {
                Section("界面与默认搜索引擎") {
                    Picker("标签栏布局", selection: $store.layoutStyle) {
                        ForEach(TabLayoutStyle.allCases) { style in
                            Text(style.label).tag(style)
                        }
                    }

                    Toggle("下滑或深挖页面时自动微缩状态栏为角落气泡", isOn: $store.autoCollapseChrome)

                    Picker("默认搜索引擎", selection: $store.searchEnginePreset) {
                        ForEach(SearchEnginePreset.allCases) { preset in
                            Text(preset.label).tag(preset)
                        }
                    }

                    if store.searchEnginePreset == .custom {
                        TextField("自定义搜索地址（用 %s 代替关键词）", text: $store.customSearchTemplate)
                            .textFieldStyle(.roundedBorder)
                    } else {
                        LabeledContent("当前生效模板", value: store.effectiveSearchTemplate)
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }

                Section("隐私、Cookie 与密码本") {
                    HStack {
                        Text("加密密码本（macOS 钥匙串）")
                        Spacer()
                        Button("打开密码本 (\(store.vault.credentials.count))") {
                            store.showSettingsSheet = false
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                                store.showPasswordsPanel = true
                            }
                        }
                    }

                    HStack {
                        Text("Cookie、缓存与站点数据（默认持久化保存）")
                            .font(.caption)
                        Spacer()
                        Button(cacheCleared ? "已清理" : "清理缓存与 Cookie", role: .destructive) {
                            store.clearCookiesAndCache {
                                cacheCleared = true
                            }
                        }
                    }
                }

                Section("BloodBrowser 内核引擎") {
                    LabeledContent("当前安装版本", value: store.updater.installedReleaseTag.isEmpty ? store.engine.installedVersion : store.updater.installedReleaseTag)
                    LabeledContent("运行状态", value: store.engine.isRunning ? "运行中 (\(store.engine.baseURL))" : "未启动 / CLI 按需调用")
                    HStack {
                        Button("重启后端") { store.engine.restartDaemon() }
                        Button("停止后端") { store.engine.stopDaemon() }
                    }
                }

                Section("GitHub 自动更新 (context-dot-dev/blood-browser)") {
                    Picker("检查频率", selection: Binding(
                        get: { store.updater.frequency },
                        set: { store.updater.frequency = $0 }
                    )) {
                        ForEach(UpdateFrequency.allCases) { freq in
                            Text(freq.label).tag(freq)
                        }
                    }

                    Toggle("检测到新版本时自动下载、校验并重启内核", isOn: Binding(
                        get: { store.updater.autoInstall },
                        set: { store.updater.autoInstall = $0 }
                    ))

                    LabeledContent("上次检查", value: store.updater.lastCheckDate?.formatted() ?? "从未")
                    LabeledContent("远端最新", value: store.updater.latestVersion)

                    if store.updater.isDownloading || store.updater.downloadProgress > 0 {
                        VStack(alignment: .leading, spacing: 5) {
                            ProgressView(value: store.updater.downloadProgress)
                                .progressViewStyle(.linear)
                            if !store.updater.downloadDetail.isEmpty {
                                Text(store.updater.downloadDetail)
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                            }
                        }
                    }

                    Text(store.updater.statusMessage)
                        .font(.caption)
                        .foregroundColor(.secondary)

                    HStack {
                        Button(store.updater.isChecking ? "正在检查…" : "立即检查更新") {
                            Task {
                                await store.updater.checkForUpdates(engine: store.engine, allowAutoInstall: false)
                            }
                        }
                        .disabled(store.updater.isChecking || store.updater.isDownloading)

                        if let release = store.updater.availableRelease {
                            Button(store.updater.isDownloading ? "正在更新…" : "下载并更新至 \(release.tagName)") {
                                Task {
                                    await store.updater.installRelease(release, engine: store.engine)
                                }
                            }
                            .buttonStyle(.borderedProminent)
                            .disabled(store.updater.isDownloading)

                            Link("Release 页面", destination: URL(string: release.htmlURL)!)
                        }
                    }
                }
            }
            .formStyle(.grouped)
        }
        .frame(width: 560, height: 590)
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
