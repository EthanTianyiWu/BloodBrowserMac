import SwiftUI
import AppKit

// MARK: - 设置与 GitHub 自动更新
struct SettingsSheetView: View {
    @EnvironmentObject var store: BrowserStore
    @Environment(\.dismiss) var dismiss

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("设置与后端更新")
                    .font(.headline)
                Spacer()
                Button("完成") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
            .padding()

            Divider()

            Form {
                Section("界面与布局") {
                    Picker("标签栏布局", selection: $store.layoutStyle) {
                        ForEach(TabLayoutStyle.allCases) { style in
                            Text(style.label).tag(style)
                        }
                    }
                    TextField("搜索引擎模板 (%s)", text: $store.searchEngineTemplate)
                }

                Section("Blood Browser 后端引擎") {
                    LabeledContent("当前安装版本", value: store.engine.installedVersion)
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

                    Toggle("检测到新版本时自动下载并集成", isOn: Binding(
                        get: { store.updater.autoInstall },
                        set: { store.updater.autoInstall = $0 }
                    ))

                    LabeledContent("上次检查", value: store.updater.lastCheckDate?.formatted() ?? "从未")
                    LabeledContent("远端最新", value: store.updater.latestVersion)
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
                            Button(store.updater.isDownloading ? "正在下载…" : "下载并集成 \(release.tagName)") {
                                Task {
                                    await store.updater.installRelease(release, engine: store.engine)
                                }
                            }
                            .buttonStyle(.borderedProminent)
                            .disabled(store.updater.isDownloading)

                            Link("在浏览器打开", destination: URL(string: release.htmlURL)!)
                        }
                    }
                }
            }
            .formStyle(.grouped)
        }
        .frame(width: 540, height: 500)
    }
}

// MARK: - 插件管理器
struct ExtensionsSheetView: View {
    @EnvironmentObject var store: BrowserStore
    @Environment(\.dismiss) var dismiss
    @State private var errorMessage: String?

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("插件管理")
                    .font(.headline)
                Spacer()
                Button("加载已解压插件…") { pickExtensionFolder() }
                Button("关闭") { dismiss() }
            }
            .padding()
            Divider()

            if let err = errorMessage {
                Text(err)
                    .font(.caption)
                    .foregroundColor(.red)
                    .padding(8)
            }

            if store.extensions.extensions.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "puzzlepiece.extension")
                        .font(.system(size: 32))
                        .foregroundColor(.secondary)
                    Text("尚未安装插件")
                        .font(.headline)
                    Text("点击右上角「加载已解压插件…」，选择包含 manifest.json 的目录即可注入自定义 JS/CSS。")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 340)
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
                            Toggle("", isOn: Binding(
                                get: { ext.isEnabled },
                                set: { _ in store.extensions.toggleExtension(ext.id) }
                            ))
                            .labelsHidden()
                            Button(role: .destructive) {
                                store.extensions.removeExtension(ext.id)
                            } label: {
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
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "安装插件"
        if panel.runModal() == .OK, let url = panel.url {
            do {
                try store.extensions.installUnpackedExtension(from: url)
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
                Text("书签").font(.headline)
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
                        Button("打开") {
                            store.navigateActiveTab(input: item.url)
                            dismiss()
                        }
                        Button(role: .destructive) {
                            store.removeBookmark(item.id)
                        } label: {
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
                            .font(.caption2)
                            .foregroundColor(.secondary)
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

// MARK: - 快速标签切换 (⌘K)
struct QuickSwitcherView: View {
    @EnvironmentObject var store: BrowserStore
    @Environment(\.dismiss) var dismiss
    @State private var query = ""

    var filtered: [BrowserTab] {
        guard !query.isEmpty else { return store.tabs }
        return store.tabs.filter {
            $0.title.localizedCaseInsensitiveContains(query) ||
            $0.urlString.localizedCaseInsensitiveContains(query)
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
