import SwiftUI

struct ContentView: View {
    @EnvironmentObject var store: BrowserStore

    var body: some View {
        NavigationSplitView {
            if store.layoutStyle == .sidebar {
                SidebarTabsView()
                    .navigationSplitViewColumnWidth(min: 196, ideal: 220, max: 280)
            }
        } detail: {
            VStack(spacing: 0) {
                if store.layoutStyle == .top {
                    TopTabStripView()
                }
                UnifiedToolbarView()
                Divider()
                MainViewportView()
            }
        }
        .sheet(isPresented: $store.showSettingsSheet) {
            SettingsSheetView()
                .environmentObject(store)
        }
        .sheet(isPresented: $store.showExtensionsPanel) {
            ExtensionsSheetView()
                .environmentObject(store)
        }
        .sheet(isPresented: $store.showBookmarksPanel) {
            BookmarksSheetView()
                .environmentObject(store)
        }
        .sheet(isPresented: $store.showHistoryPanel) {
            HistorySheetView()
                .environmentObject(store)
        }
        .sheet(isPresented: $store.showQuickSwitcher) {
            QuickSwitcherView()
                .environmentObject(store)
        }
    }
}

struct SidebarTabsView: View {
    @EnvironmentObject var store: BrowserStore

    var pinnedTabs: [BrowserTab] { store.tabs.filter(\.isPinned) }
    var regularTabs: [BrowserTab] { store.tabs.filter { !$0.isPinned } }

    var body: some View {
        VStack(spacing: 10) {
            if !pinnedTabs.isEmpty {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 40))], spacing: 6) {
                    ForEach(pinnedTabs) { tab in
                        Button {
                            store.selectTab(tab.id)
                        } label: {
                            Text(String(tab.title.prefix(1)).uppercased())
                                .font(.system(size: 13, weight: .semibold, design: .rounded))
                                .frame(width: 40, height: 34)
                                .background(store.selectedTabID == tab.id ? Color.accentColor.opacity(0.2) : Color.secondary.opacity(0.1))
                                .cornerRadius(8)
                        }
                        .buttonStyle(.plain)
                        .help(tab.title)
                    }
                }
                .padding(.horizontal, 10)
            }

            List(selection: $store.selectedTabID) {
                ForEach(regularTabs) { tab in
                    HStack(spacing: 8) {
                        Text(tab.isStartPage ? "⌂" : tab.engineMode.shortBadge)
                            .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                            .foregroundColor(tab.isStartPage ? .secondary : (tab.engineMode == .blood ? Color(red: 0.88, green: 0.31, blue: 0.24) : .blue))
                            .frame(width: 17, height: 17)
                            .background(Color.secondary.opacity(0.12))
                            .cornerRadius(4)

                        Text(tab.title)
                            .font(.system(size: 12.5))
                            .lineLimit(1)

                        Spacer()

                        Button {
                            store.closeTab(tab.id)
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundColor(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                    .tag(tab.id)
                    .contentShape(Rectangle())
                    .onTapGesture { store.selectTab(tab.id) }
                    .contextMenu {
                        Button(tab.isPinned ? "取消固定" : "固定标签页") { store.togglePin(tab.id) }
                        Button("关闭标签页") { store.closeTab(tab.id) }
                    }
                }
            }
            .listStyle(.sidebar)

            HStack {
                Button {
                    store.newTab()
                } label: {
                    Label("新建标签页", systemImage: "plus")
                        .font(.system(size: 12, weight: .medium))
                }
                .buttonStyle(.borderless)
                Spacer()
                Button {
                    store.showSettingsSheet = true
                } label: {
                    Image(systemName: "gearshape")
                }
                .buttonStyle(.borderless)
                .help("设置与后端更新")
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 10)
        }
        .padding(.top, 8)
    }
}

struct TopTabStripView: View {
    @EnvironmentObject var store: BrowserStore

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(store.tabs) { tab in
                    HStack(spacing: 6) {
                        Text(tab.title)
                            .font(.system(size: 12))
                            .lineLimit(1)
                            .frame(maxWidth: 150)
                        Button {
                            store.closeTab(tab.id)
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 9))
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(store.selectedTabID == tab.id ? Color.accentColor.opacity(0.18) : Color.secondary.opacity(0.08))
                    .cornerRadius(8)
                    .onTapGesture { store.selectTab(tab.id) }
                }

                Button {
                    store.newTab()
                } label: {
                    Image(systemName: "plus")
                        .padding(6)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
        }
        .background(.ultraThinMaterial)
    }
}

struct UnifiedToolbarView: View {
    @EnvironmentObject var store: BrowserStore

    var body: some View {
        HStack(spacing: 8) {
            HStack(spacing: 6) {
                Button(action: store.goBack) {
                    Image(systemName: "chevron.left")
                }
                .disabled(!(store.activeTab?.canGoBack ?? false))
                .help("后退 (⌘[)")

                Button(action: store.goForward) {
                    Image(systemName: "chevron.right")
                }
                .disabled(!(store.activeTab?.canGoForward ?? false))
                .help("前进 (⌘])")

                Button(action: store.goHome) {
                    Image(systemName: "house")
                }
                .help("回到主页")

                Button(action: store.reloadActiveTab) {
                    Image(systemName: store.activeTab?.isLoading == true ? "xmark" : "arrow.clockwise")
                }
                .help("刷新 (⌘R)")
            }
            .buttonStyle(.borderless)

            // Liquid Glass Omnibox
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)

                TextField("输入网址或搜索关键词…", text: $store.addressBarText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                    .onSubmit {
                        store.navigateActiveTab(input: store.addressBarText)
                    }

                if let tab = store.activeTab, !tab.isStartPage {
                    Button {
                        store.addBookmarkForActiveTab()
                    } label: {
                        Image(systemName: store.bookmarks.contains(where: { $0.url == tab.urlString }) ? "star.fill" : "star")
                            .font(.system(size: 11))
                            .foregroundColor(store.bookmarks.contains(where: { $0.url == tab.urlString }) ? .orange : .secondary)
                    }
                    .buttonStyle(.plain)
                    .help("收藏此页")
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .macLiquidGlass(in: Capsule(), interactive: true)

            if let tab = store.activeTab {
                Button {
                    store.toggleEngineModeForActiveTab()
                } label: {
                    Text(tab.engineMode.label)
                        .font(.system(size: 11, weight: .medium))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .foregroundColor(tab.engineMode == .blood ? Color(red: 0.88, green: 0.31, blue: 0.24) : .blue)
                        .macLiquidGlass(in: Capsule(), interactive: true)
                }
                .buttonStyle(.plain)
                .help("切换 Blood 后端引擎 / 原生 WebKit (⌘⇧E)")
            }

            HStack(spacing: 6) {
                Button { store.showExtensionsPanel = true } label: {
                    Image(systemName: "puzzlepiece.extension")
                }
                .help("插件管理")

                Button { store.showBookmarksPanel = true } label: {
                    Image(systemName: "book")
                }
                .help("收藏夹 (⌘⇧B)")

                Button { store.showHistoryPanel = true } label: {
                    Image(systemName: "clock.arrow.circlepath")
                }
                .help("历史记录 (⌘Y)")

                Button { store.showSettingsSheet = true } label: {
                    Image(systemName: "slider.horizontal.3")
                }
                .help("设置与自动更新 (⌘,)")
            }
            .buttonStyle(.borderless)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.ultraThinMaterial)
    }
}

struct MacStartPageView: View {
    @EnvironmentObject var store: BrowserStore

    var body: some View {
        ScrollView {
            VStack(spacing: 32) {
                Spacer(minLength: 80)

                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(Color.primary.opacity(0.82), lineWidth: 2.4)
                        .frame(width: 52, height: 52)
                        .offset(x: -8, y: -5)
                    Circle()
                        .stroke(Color.primary.opacity(0.82), lineWidth: 2.4)
                        .frame(width: 40, height: 40)
                        .offset(x: 11, y: 9)
                    Circle()
                        .fill(Color(red: 0.88, green: 0.31, blue: 0.24))
                        .frame(width: 7, height: 7)
                        .offset(x: -21, y: -19)
                }
                .frame(height: 70)

                VStack(alignment: .leading, spacing: 14) {
                    Text("收藏")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(.secondary)

                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 84), spacing: 16)], spacing: 18) {
                        ForEach(store.bookmarks.filter(\.showOnStartPage)) { item in
                            Button {
                                store.navigateActiveTab(input: item.url)
                            } label: {
                                VStack(spacing: 8) {
                                    Text(item.initial)
                                        .font(.system(size: 20, weight: .semibold, design: .rounded))
                                        .frame(width: 58, height: 58)
                                        .background(Color.secondary.opacity(0.09), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                                    Text(item.title)
                                        .font(.system(size: 12))
                                        .foregroundColor(.primary)
                                        .lineLimit(1)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .frame(maxWidth: 540)
                .padding(.horizontal, 32)

                Spacer(minLength: 80)
            }
            .frame(maxWidth: .infinity)
        }
    }
}

struct MainViewportView: View {
    @EnvironmentObject var store: BrowserStore

    var body: some View {
        if let tab = store.activeTab {
            if tab.isStartPage {
                MacStartPageView()
            } else if let error = tab.lastError, tab.engineMode == .blood {
                VStack(spacing: 14) {
                    Image(systemName: "bolt.slash")
                        .font(.system(size: 36))
                        .foregroundColor(.secondary)
                    Text("Blood 后端暂未就绪")
                        .font(.headline)
                    Text(error)
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 460)
                    HStack(spacing: 12) {
                        Button("立即下载/更新 Blood 后端") {
                            store.showSettingsSheet = true
                        }
                        .buttonStyle(.borderedProminent)
                        Button("切换此标签页至 WebKit 原生") {
                            store.toggleEngineModeForActiveTab()
                        }
                        .buttonStyle(.bordered)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                switch tab.displayMode {
                case .visual:
                    WebContentView(
                        tab: tab,
                        extensionPayload: store.extensions.buildInjectionPayload(for: tab.urlString)
                    ) { newTitle in
                        if let i = store.tabs.firstIndex(where: { $0.id == tab.id }) {
                            store.tabs[i].title = newTitle
                        }
                    }
                case .reader:
                    ScrollView {
                        VStack(alignment: .leading, spacing: 12) {
                            Text(tab.title).font(.title.bold())
                            Text(tab.urlString).font(.caption).foregroundColor(.secondary)
                            Divider()
                            Text(tab.markdownContent.isEmpty ? "暂无可提取的正文文本。" : tab.markdownContent)
                                .font(.system(size: 15, design: .serif))
                                .lineSpacing(6)
                                .textSelection(.enabled)
                        }
                        .padding(32)
                        .frame(maxWidth: 740, alignment: .leading)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                case .html:
                    ScrollView {
                        Text(tab.renderedHTML.isEmpty ? "当前为原生 WebKit 模式，请切换至 Blood 引擎查看原始 DOM/HTML。" : tab.renderedHTML)
                            .font(.system(size: 12, design: .monospaced))
                            .textSelection(.enabled)
                            .padding(16)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
        }
    }
}
