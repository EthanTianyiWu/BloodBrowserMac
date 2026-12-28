import SwiftUI
import AppKit

// MARK: - Ambient macOS Vibrancy Backing
struct VibrancyBackground: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .sidebar
    var blendingMode: NSVisualEffectView.BlendingMode = .behindWindow

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = .active
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
    }
}

struct ContentView: View {
    @EnvironmentObject var store: BrowserStore
    @State private var sidebarVisible = true

    private var shouldShowCollapsedBubble: Bool {
        store.isChromeCollapsed && store.activeTab?.isStartPage == false && store.activeTab?.lastError == nil
    }

    var body: some View {
        ZStack {
            // Soft desktop-tinted translucent shell
            VibrancyBackground(material: .sidebar, blendingMode: .behindWindow)
                .ignoresSafeArea()

            HStack(spacing: 0) {
                if store.layoutStyle == .sidebar && sidebarVisible && !shouldShowCollapsedBubble {
                    RefinedSidebarView(sidebarVisible: $sidebarVisible)
                        .frame(width: 232)
                        .transition(.move(edge: .leading).combined(with: .opacity))
                }

                // Frameless inset floating page canvas
                VStack(spacing: 0) {
                    if store.layoutStyle == .top && !shouldShowCollapsedBubble {
                        RefinedTopTabsBar()
                            .transition(.move(edge: .top).combined(with: .opacity))
                    }

                    if !(store.layoutStyle == .top && shouldShowCollapsedBubble) {
                        FloatingCanvasHeader(sidebarVisible: $sidebarVisible)
                            .padding(.horizontal, 12)
                            .padding(.top, store.layoutStyle == .top ? 4 : 10)
                            .padding(.bottom, 8)
                            .transition(.move(edge: .top).combined(with: .opacity))
                    }

                    ZStack {
                        MainViewportView()
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color(nsColor: .windowBackgroundColor))
                    .clipShape(RoundedRectangle(cornerRadius: shouldShowCollapsedBubble ? 10 : 13, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: shouldShowCollapsedBubble ? 10 : 13, style: .continuous)
                            .stroke(Color.primary.opacity(0.08), lineWidth: 0.7)
                    )
                    .shadow(color: Color.black.opacity(0.09), radius: 14, x: 0, y: 4)
                    .padding(.horizontal, shouldShowCollapsedBubble ? 6 : 10)
                    .padding(.top, (store.layoutStyle == .top && shouldShowCollapsedBubble) ? 6 : 0)
                    .padding(.bottom, shouldShowCollapsedBubble ? 6 : 10)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .animation(.spring(response: 0.24, dampingFraction: 0.88), value: shouldShowCollapsedBubble)

            // Floating Liquid Glass bubble when chrome is collapsed
            if shouldShowCollapsedBubble {
                CollapsedChromeBubbleOverlay()
                    .transition(.scale(scale: 0.65).combined(with: .opacity))
            }

            // Subtle transient toast (e.g. Web App installed)
            if let toast = store.statusToast {
                VStack {
                    Spacer()
                    Text(toast)
                        .font(.system(size: 12.5, weight: .medium))
                        .padding(.horizontal, 16)
                        .padding(.vertical, 9)
                        .macLiquidGlass(in: Capsule(), interactive: false)
                        .shadow(color: Color.black.opacity(0.14), radius: 10, x: 0, y: 4)
                        .padding(.bottom, 22)
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }

            // Floating Save-Password Prompt Banner (top-right, non-blocking)
            if let prompt = store.pendingPasswordPrompt {
                VStack {
                    HStack {
                        Spacer()
                        HStack(spacing: 12) {
                            Image(systemName: "key.fill")
                                .foregroundColor(Color(red: 0.88, green: 0.31, blue: 0.24))
                            VStack(alignment: .leading, spacing: 2) {
                                Text("保存到加密密码本？")
                                    .font(.system(size: 12.5, weight: .semibold))
                                Text("\(prompt.domain) · \(prompt.username)")
                                    .font(.system(size: 11))
                                    .foregroundColor(.secondary)
                                    .lineLimit(1)
                            }
                            Button("忽略") { store.dismissPendingPassword() }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            Button("保存") { store.confirmSavePendingPassword() }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.small)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .macLiquidGlass(in: RoundedRectangle(cornerRadius: 14, style: .continuous), interactive: true)
                        .shadow(color: Color.black.opacity(0.14), radius: 14, x: 0, y: 6)
                        .padding(.top, 52)
                        .padding(.trailing, 18)
                    }
                    Spacer()
                }
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.24, dampingFraction: 0.88), value: shouldShowCollapsedBubble)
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
        .sheet(isPresented: $store.showPasswordsPanel) {
            PasswordsSheetView()
                .environmentObject(store)
        }
        .sheet(isPresented: $store.showQuickSwitcher) {
            QuickSwitcherView()
                .environmentObject(store)
        }
        .sheet(item: $store.activePopupExtension) { ext in
            ExtensionPopupSheetView(ext: ext)
        }
    }
}

// MARK: - Refined Floating Sidebar (Arc + Search inspired)
struct RefinedSidebarView: View {
    @EnvironmentObject var store: BrowserStore
    @Binding var sidebarVisible: Bool
    @State private var hoveredTabID: UUID?

    private var pinnedTabs: [BrowserTab] { store.tabs.filter(\.isPinned) }
    private var regularTabs: [BrowserTab] { store.tabs.filter { !$0.isPinned } }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Top breathing room for macOS traffic lights + minimal brand dot
            HStack {
                Spacer()
                HStack(spacing: 5) {
                    Circle()
                        .fill(Color(red: 0.88, green: 0.31, blue: 0.24))
                        .frame(width: 6, height: 6)
                    Text("Hydrogen")
                        .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                        .foregroundColor(.secondary)
                }
                Spacer()
                Button {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                        sidebarVisible = false
                    }
                } label: {
                    Image(systemName: "sidebar.left")
                        .font(.system(size: 12.5))
                        .foregroundColor(.secondary)
                }
                .buttonStyle(.plain)
                .help("隐藏侧边栏")
            }
            .padding(.top, 12)
            .padding(.horizontal, 14)

            // Pinned Favorites / Tabs Grid
            if !pinnedTabs.isEmpty {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 46), spacing: 8)], spacing: 8) {
                    ForEach(pinnedTabs) { tab in
                        let selected = (store.selectedTabID == tab.id)
                        Button {
                            withAnimation(.easeOut(duration: 0.14)) {
                                store.selectTab(tab.id)
                            }
                        } label: {
                            Text(String(tab.title.prefix(1)).uppercased())
                                .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                                .foregroundColor(selected ? .primary : .secondary)
                                .frame(height: 38)
                                .frame(maxWidth: .infinity)
                                .background(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .fill(selected ? Color.primary.opacity(0.11) : Color.primary.opacity(0.05))
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .stroke(selected ? Color.primary.opacity(0.22) : Color.clear, lineWidth: 0.8)
                                )
                        }
                        .buttonStyle(.plain)
                        .help(tab.title)
                    }
                }
                .padding(.horizontal, 12)
            }

            // Soft New Tab pill
            Button {
                withAnimation(.spring(response: 0.26, dampingFraction: 0.84)) {
                    store.newTab()
                }
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: "plus")
                        .font(.system(size: 11.5, weight: .semibold))
                    Text("新建标签页")
                        .font(.system(size: 12.5, weight: .medium))
                    Spacer()
                    Text("⌘T")
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundColor(.secondary.opacity(0.75))
                }
                .foregroundColor(.secondary)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 12)

            // Open Tabs List
            ScrollView {
                VStack(spacing: 3) {
                    ForEach(regularTabs) { tab in
                        let isSelected = (store.selectedTabID == tab.id)
                        let isHovered = (hoveredTabID == tab.id)

                        HStack(spacing: 8) {
                            // Subtle engine dot
                            Circle()
                                .fill(tab.isStartPage ? Color.secondary.opacity(0.35) : (tab.engineMode == .blood ? Color(red: 0.88, green: 0.31, blue: 0.24) : Color.blue.opacity(0.85)))
                                .frame(width: 6, height: 6)

                            Text(tab.title)
                                .font(.system(size: 12.5, weight: isSelected ? .medium : .regular))
                                .foregroundColor(isSelected ? .primary : .primary.opacity(0.78))
                                .lineLimit(1)

                            Spacer(minLength: 4)

                            if isHovered || isSelected {
                                Button {
                                    withAnimation(.easeOut(duration: 0.14)) {
                                        store.closeTab(tab.id)
                                    }
                                } label: {
                                    Image(systemName: "xmark")
                                        .font(.system(size: 9, weight: .semibold))
                                        .foregroundColor(.secondary)
                                        .frame(width: 18, height: 18)
                                        .background(Color.primary.opacity(0.07), in: Circle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7.5)
                        .background(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(isSelected ? Color(nsColor: .controlBackgroundColor).opacity(0.92) : (isHovered ? Color.primary.opacity(0.045) : Color.clear))
                        )
                        .shadow(color: isSelected ? Color.black.opacity(0.06) : Color.clear, radius: 4, x: 0, y: 1)
                        .contentShape(Rectangle())
                        .onHover { inside in hoveredTabID = inside ? tab.id : nil }
                        .onTapGesture {
                            withAnimation(.easeOut(duration: 0.14)) {
                                store.selectTab(tab.id)
                            }
                        }
                        .contextMenu {
                            Button(tab.isPinned ? "取消固定" : "固定标签页") { store.togglePin(tab.id) }
                            Button("关闭标签页") { store.closeTab(tab.id) }
                        }
                    }
                }
                .padding(.horizontal, 10)
            }

            Spacer(minLength: 0)

            // Bottom subtle utility dock
            HStack(spacing: 4) {
                SidebarIconButton(icon: "book", help: "收藏夹 (⌘⇧B)") { store.showBookmarksPanel = true }
                SidebarIconButton(icon: "clock", help: "历史记录 (⌘Y)") { store.showHistoryPanel = true }
                SidebarIconButton(icon: "key", help: "加密密码本") { store.showPasswordsPanel = true }
                SidebarIconButton(icon: "puzzlepiece.extension", help: "插件管理") { store.showExtensionsPanel = true }
                SidebarIconButton(
                    icon: store.adBlockEnabled ? "shield.fill" : "shield.slash",
                    help: store.adBlockEnabled ? "内置广告屏蔽：已开启" : "内置广告屏蔽：已关闭"
                ) {
                    store.adBlockEnabled.toggle()
                    store.showToast(store.adBlockEnabled ? "内置广告图层屏蔽已开启" : "内置广告图层屏蔽已关闭")
                }
                SidebarIconButton(
                    icon: store.smartDarkMode ? "moon.fill" : "sun.max",
                    help: store.smartDarkMode ? "页面智能深色：已开启" : "页面智能深色：已关闭"
                ) {
                    store.smartDarkMode.toggle()
                    store.showToast(store.smartDarkMode ? "页面智能深色已开启" : "页面智能深色已关闭")
                }
                SidebarIconButton(
                    icon: store.adBlockEnabled ? "shield.fill" : "shield.slash",
                    help: store.adBlockEnabled ? "内置广告屏蔽：已开启（点击关闭）" : "内置广告屏蔽：已关闭（点击开启）"
                ) {
                    store.adBlockEnabled.toggle()
                    store.showToast(store.adBlockEnabled ? "内置广告图层屏蔽已开启" : "内置广告图层屏蔽已关闭")
                }
                SidebarIconButton(
                    icon: store.smartDarkMode ? "moon.fill" : "sun.max",
                    help: store.smartDarkMode ? "页面智能深色：已开启（点击关闭）" : "页面智能深色：已关闭（点击开启）"
                ) {
                    store.smartDarkMode.toggle()
                    store.showToast(store.smartDarkMode ? "页面智能深色已开启" : "页面智能深色已关闭")
                }
                Spacer()
                SidebarIconButton(icon: "gearshape", help: "设置与更新 (⌘,)") { store.showSettingsSheet = true }
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 12)
        }
    }
}

private struct SidebarIconButton: View {
    let icon: String
    let help: String
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 13))
                .foregroundColor(hovered ? .primary : .secondary)
                .frame(width: 28, height: 28)
                .background(hovered ? Color.primary.opacity(0.07) : Color.clear, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .help(help)
    }
}

// MARK: - Top Tabs Strip (Optional Chrome Style)
struct RefinedTopTabsBar: View {
    @EnvironmentObject var store: BrowserStore

    var body: some View {
        HStack(spacing: 8) {
            // Scrollable tabs strip with breathing room for macOS traffic lights
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(store.tabs) { tab in
                        let selected = store.selectedTabID == tab.id
                        HStack(spacing: 6) {
                            Circle()
                                .fill(tab.isStartPage ? Color.secondary.opacity(0.35) : (tab.engineMode == .blood ? Color(red: 0.88, green: 0.31, blue: 0.24) : Color.blue.opacity(0.85)))
                                .frame(width: 5.5, height: 5.5)
                            Text(tab.title)
                                .font(.system(size: 12, weight: selected ? .medium : .regular))
                                .lineLimit(1)
                                .frame(maxWidth: 160)
                            Button { store.closeTab(tab.id) } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 8.5, weight: .semibold))
                                    .foregroundColor(.secondary)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6)
                        .background(selected ? Color(nsColor: .controlBackgroundColor).opacity(0.92) : Color.primary.opacity(0.045), in: Capsule())
                        .onTapGesture { store.selectTab(tab.id) }
                        .contextMenu {
                            Button(tab.isPinned ? "取消固定" : "固定标签页") { store.togglePin(tab.id) }
                            Button("关闭标签页") { store.closeTab(tab.id) }
                        }
                    }

                    Button { store.newTab() } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundColor(.secondary)
                            .frame(width: 26, height: 26)
                            .background(Color.primary.opacity(0.045), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .help("新建标签页 (⌘T)")
                }
            }

            // Always-accessible utility icons matching the sidebar dock
            HStack(spacing: 2) {
                SidebarIconButton(icon: "book", help: "收藏夹 (⌘⇧B)") { store.showBookmarksPanel = true }
                SidebarIconButton(icon: "clock", help: "历史记录 (⌘Y)") { store.showHistoryPanel = true }
                SidebarIconButton(icon: "key", help: "加密密码本 (⌘⇧P)") { store.showPasswordsPanel = true }
                SidebarIconButton(icon: "puzzlepiece.extension", help: "插件管理") { store.showExtensionsPanel = true }
                SidebarIconButton(
                    icon: store.adBlockEnabled ? "shield.fill" : "shield.slash",
                    help: store.adBlockEnabled ? "内置广告屏蔽：已开启" : "内置广告屏蔽：已关闭"
                ) {
                    store.adBlockEnabled.toggle()
                    store.showToast(store.adBlockEnabled ? "内置广告图层屏蔽已开启" : "内置广告图层屏蔽已关闭")
                }
                SidebarIconButton(
                    icon: store.smartDarkMode ? "moon.fill" : "sun.max",
                    help: store.smartDarkMode ? "页面智能深色：已开启" : "页面智能深色：已关闭"
                ) {
                    store.smartDarkMode.toggle()
                    store.showToast(store.smartDarkMode ? "页面智能深色已开启" : "页面智能深色已关闭")
                }
                SidebarIconButton(
                    icon: store.adBlockEnabled ? "shield.fill" : "shield.slash",
                    help: store.adBlockEnabled ? "内置广告屏蔽：已开启（点击关闭）" : "内置广告屏蔽：已关闭（点击开启）"
                ) {
                    store.adBlockEnabled.toggle()
                    store.showToast(store.adBlockEnabled ? "内置广告图层屏蔽已开启" : "内置广告图层屏蔽已关闭")
                }
                SidebarIconButton(
                    icon: store.smartDarkMode ? "moon.fill" : "sun.max",
                    help: store.smartDarkMode ? "页面智能深色：已开启（点击关闭）" : "页面智能深色：已关闭（点击开启）"
                ) {
                    store.smartDarkMode.toggle()
                    store.showToast(store.smartDarkMode ? "页面智能深色已开启" : "页面智能深色已关闭")
                }
                SidebarIconButton(icon: "gearshape", help: "设置与内核更新 (⌘,)") { store.showSettingsSheet = true }
            }
            .padding(.horizontal, 4)
            .padding(.vertical, 2)
            .background(Color.primary.opacity(0.04), in: Capsule())
        }
        .padding(.leading, 76)
        .padding(.trailing, 12)
        .padding(.top, 10)
        .padding(.bottom, 4)
    }
}

// MARK: - Quiet Floating Header Bar above the Canvas
struct FloatingCanvasHeader: View {
    @EnvironmentObject var store: BrowserStore
    @Binding var sidebarVisible: Bool
    @FocusState private var addressFocused: Bool

    var body: some View {
        HStack(spacing: 10) {
            if store.layoutStyle == .sidebar && !sidebarVisible {
                Button {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                        sidebarVisible = true
                    }
                } label: {
                    Image(systemName: "sidebar.left")
                        .font(.system(size: 13))
                        .foregroundColor(.secondary)
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(.plain)
                .padding(.leading, 58) // Leave clean space for macOS traffic lights
            }

            // Navigation cluster
            HStack(spacing: 2) {
                NavIconButton(icon: "chevron.left", disabled: !(store.activeTab?.canGoBack ?? false), help: "后退", action: store.goBack)
                NavIconButton(icon: "chevron.right", disabled: !(store.activeTab?.canGoForward ?? false), help: "前进", action: store.goForward)
                NavIconButton(icon: "house", disabled: false, help: "主页", action: store.goHome)
                NavIconButton(icon: store.activeTab?.isLoading == true ? "xmark" : "arrow.clockwise", disabled: false, help: "刷新", action: store.reloadActiveTab)
            }

            Spacer(minLength: 4)

            // Centered calm Liquid Glass Omnibox pill
            HStack(spacing: 8) {
                Image(systemName: (store.activeTab?.isStartPage == true) ? "magnifyingglass" : (store.activeTab?.isSecure == true ? "lock.fill" : "exclamationmark.triangle"))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor((store.activeTab?.isStartPage == false && store.activeTab?.isSecure == false) ? .orange : .secondary)

                TextField("输入网址或搜索…", text: $store.addressBarText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                    .focused($addressFocused)
                    .onSubmit {
                        store.navigateActiveTab(input: store.addressBarText)
                    }

                if let tab = store.activeTab, !tab.isStartPage {
                    let saved = store.bookmarks.contains(where: { $0.url == tab.urlString })
                    Button(action: store.installActivePageAsApp) {
                        Image(systemName: "square.and.arrow.down")
                            .font(.system(size: 11))
                            .foregroundColor(.secondary.opacity(0.85))
                    }
                    .buttonStyle(.plain)
                    .help("将此网页安装为独立桌面应用 (⌘⇧I)")

                    Button(action: store.addBookmarkForActiveTab) {
                        Image(systemName: saved ? "star.fill" : "star")
                            .font(.system(size: 11.5))
                            .foregroundColor(saved ? .orange : .secondary.opacity(0.8))
                    }
                    .buttonStyle(.plain)
                    .help("收藏此页")
                }
            }
            .padding(.horizontal, 14)
            .frame(maxWidth: 520, minHeight: 33, maxHeight: 33)
            .macLiquidGlass(in: Capsule(), interactive: true)
            .overlay(
                Capsule()
                    .stroke(addressFocused ? Color.accentColor.opacity(0.45) : Color.clear, lineWidth: 1.2)
            )

            Spacer(minLength: 4)

            // Compact Dual-Engine Switcher Pill
            if let tab = store.activeTab {
                Button(action: store.toggleEngineModeForActiveTab) {
                    HStack(spacing: 5) {
                        Circle()
                            .fill(tab.engineMode == .blood ? Color(red: 0.88, green: 0.31, blue: 0.24) : Color.blue)
                            .frame(width: 6.5, height: 6.5)
                        Text(tab.engineMode == .blood ? "Blood" : "WebKit")
                            .font(.system(size: 11.5, weight: .medium, design: .rounded))
                    }
                    .padding(.horizontal, 11)
                    .frame(height: 30)
                }
                .buttonStyle(.plain)
                .macLiquidGlass(in: Capsule(), interactive: true)
                .help("在 BloodBrowser 内核与 WebKit 原生间切换 (⌘⇧E)")
            }

            if store.layoutStyle == .sidebar && !sidebarVisible {
                HStack(spacing: 2) {
                    SidebarIconButton(icon: "key", help: "加密密码本 (⌘⇧P)") { store.showPasswordsPanel = true }
                    SidebarIconButton(icon: "gearshape", help: "设置与内核更新 (⌘,)") { store.showSettingsSheet = true }
                }
            }
        }
    }
}

private struct NavIconButton: View {
    let icon: String
    let disabled: Bool
    let help: String
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundColor(disabled ? .secondary.opacity(0.32) : (hovered ? .primary : .secondary))
                .frame(width: 28, height: 28)
                .background(hovered && !disabled ? Color.primary.opacity(0.06) : Color.clear, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .onHover { hovered = $0 }
        .help(help)
    }
}

// MARK: - Editorial Minimalist Start Page
struct MacStartPageView: View {
    @EnvironmentObject var store: BrowserStore
    @State private var quickQuery = ""
    @FocusState private var queryFocused: Bool

    var body: some View {
        ZStack {
            // Barely-there ambient editorial glow
            RadialGradient(
                colors: [
                    Color(red: 0.88, green: 0.31, blue: 0.24).opacity(0.045),
                    Color.clear
                ],
                center: .top,
                startRadius: 20,
                endRadius: 520
            )
            .ignoresSafeArea()

            VStack(spacing: 30) {
                Spacer()

                // Minimalist geometric brand mark matching the App Icon
                ZStack {
                    RoundedRectangle(cornerRadius: 15, style: .continuous)
                        .stroke(Color.primary.opacity(0.86), lineWidth: 2.3)
                        .frame(width: 54, height: 54)
                        .offset(x: -9, y: -5)
                    Circle()
                        .stroke(Color.primary.opacity(0.86), lineWidth: 2.3)
                        .frame(width: 42, height: 42)
                        .offset(x: 11, y: 9)
                    Circle()
                        .fill(Color(red: 0.88, green: 0.31, blue: 0.24))
                        .frame(width: 7.5, height: 7.5)
                        .offset(x: -22, y: -20)
                }
                .frame(height: 76)

                // Quiet centered search bar
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundColor(.secondary)
                    TextField("搜索或直达任意网站…", text: $quickQuery)
                        .textFieldStyle(.plain)
                        .font(.system(size: 14.5))
                        .focused($queryFocused)
                        .onSubmit {
                            guard !quickQuery.trimmingCharacters(in: .whitespaces).isEmpty else { return }
                            store.navigateActiveTab(input: quickQuery)
                            quickQuery = ""
                        }
                }
                .padding(.horizontal, 18)
                .frame(width: 460, height: 46)
                .background(Color.primary.opacity(0.04), in: Capsule())
                .overlay(
                    Capsule()
                        .stroke(queryFocused ? Color.primary.opacity(0.25) : Color.primary.opacity(0.08), lineWidth: 0.9)
                )

                // Favorites shelf
                let favorites = store.bookmarks.filter(\.showOnStartPage)
                if !favorites.isEmpty {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 84), spacing: 14)], spacing: 18) {
                        ForEach(favorites) { item in
                            FavoriteTileButton(item: item) {
                                store.navigateActiveTab(input: item.url)
                            }
                        }
                    }
                    .frame(maxWidth: 480)
                    .padding(.top, 8)
                }

                Spacer()

                // Discrete live engine status pill
                Button {
                    store.showSettingsSheet = true
                } label: {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(store.engine.installedVersion.contains("未安装") ? Color.orange : Color(red: 0.22, green: 0.72, blue: 0.44))
                            .frame(width: 6, height: 6)
                        let ver = store.updater.installedReleaseTag.isEmpty ? store.engine.installedVersion : store.updater.installedReleaseTag
                        Text("Hydrogen · BloodBrowser 内核 \(ver)")
                            .font(.system(size: 11, weight: .medium, design: .rounded))
                            .foregroundColor(.secondary)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 5)
                    .background(Color.primary.opacity(0.04), in: Capsule())
                }
                .buttonStyle(.plain)
                .padding(.bottom, 18)
            }
            .padding(.horizontal, 32)
        }
    }
}

private struct FavoriteTileButton: View {
    let item: BookmarkItem
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                Text(item.initial)
                    .font(.system(size: 19, weight: .semibold, design: .rounded))
                    .foregroundColor(.primary)
                    .frame(width: 58, height: 58)
                    .background(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(hovered ? Color.primary.opacity(0.09) : Color.primary.opacity(0.045))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .stroke(Color.primary.opacity(hovered ? 0.14 : 0.05), lineWidth: 0.7)
                    )
                    .scaleEffect(hovered ? 1.04 : 1.0)
                    .animation(.spring(response: 0.22, dampingFraction: 0.78), value: hovered)

                Text(item.title)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundColor(hovered ? .primary : .secondary)
                    .lineLimit(1)
            }
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
    }
}

// MARK: - Main Viewport
struct MainViewportView: View {
    @EnvironmentObject var store: BrowserStore

    var body: some View {
        if let tab = store.activeTab {
            if tab.isStartPage {
                MacStartPageView()
            } else if let error = tab.lastError, tab.engineMode == .blood {
                VStack(spacing: 14) {
                    Image(systemName: "bolt.slash")
                        .font(.system(size: 34, weight: .light))
                        .foregroundColor(.secondary)
                    Text("BloodBrowser 内核暂未就绪")
                        .font(.system(size: 16, weight: .semibold))
                    Text(error)
                        .font(.system(size: 12.5))
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 440)
                    HStack(spacing: 10) {
                        Button("打开设置下载/重启后端") { store.showSettingsSheet = true }
                            .buttonStyle(.borderedProminent)
                        Button("切换至 WebKit 原生") { store.toggleEngineModeForActiveTab() }
                            .buttonStyle(.bordered)
                    }
                    .padding(.top, 4)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                switch tab.displayMode {
                case .visual:
                    WebContentView(
                        tab: tab,
                        layoutStyle: store.layoutStyle,
                        autoCollapseEnabled: store.autoCollapseChrome,
                        smartDarkMode: store.smartDarkMode,
                        adBlockEnabled: store.adBlockEnabled,
                        httpsOnlyMode: store.httpsOnlyMode,
                        highRefreshRateEnabled: store.highRefreshRateEnabled,
                        extensionPayload: store.extensions.buildInjectionPayload(for: tab.urlString),
                        onTitleChange: { newTitle in
                            if let i = store.tabs.firstIndex(where: { $0.id == tab.id }) {
                                store.tabs[i].title = newTitle
                            }
                        },
                        onChromeEvent: { event in
                            switch event {
                            case .collapse:
                                store.collapseChrome()
                            case .expand:
                                store.expandChrome()
                            case .underlap(let hit):
                                if store.bubbleHasContentUnderneath != hit {
                                    store.bubbleHasContentUnderneath = hit
                                }
                            }
                        },
                        onPasswordDetected: { domain, user, pwd in
                            store.handleDetectedPassword(domain: domain, username: user, password: pwd)
                        },
                        autofillProvider: { host in
                            guard let match = store.vault.bestCredential(for: host) else { return nil }
                            return (match.item.username, match.password)
                        },
                        onOpenNewTab: { url in
                            store.newTab(url: url, engineMode: .webkit)
                        }
                    )
                case .reader:
                    ScrollView {
                        VStack(alignment: .leading, spacing: 14) {
                            Text(tab.title).font(.system(size: 28, weight: .bold, design: .serif))
                            Text(tab.urlString).font(.caption).foregroundColor(.secondary)
                            Divider()
                            Text(tab.markdownContent.isEmpty ? "暂无可提取的正文文本。" : tab.markdownContent)
                                .font(.system(size: 16, design: .serif))
                                .lineSpacing(7)
                                .textSelection(.enabled)
                        }
                        .padding(44)
                        .frame(maxWidth: 720, alignment: .leading)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                case .html:
                    ScrollView {
                        Text(tab.renderedHTML.isEmpty ? "当前为原生 WebKit 模式，切换至 Blood 引擎可查看原始 DOM/HTML。" : tab.renderedHTML)
                            .font(.system(size: 12, design: .monospaced))
                            .textSelection(.enabled)
                            .padding(20)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
        }
    }
}


// MARK: - Smart Collapsing Liquid Glass Bubble
/// Top mode: docks smoothly at top-left (clearing macOS traffic lights).
/// Arc / Sidebar mode: docks smoothly at bottom-left.
/// Hover briefly (0.18s) expands chrome back and shifts canvas away;
/// whispers transparent when text sits underneath and supports drag/tuck to never block clicks.
struct CollapsedChromeBubbleOverlay: View {
    @EnvironmentObject var store: BrowserStore
    @State private var isHovering = false
    @State private var hoverWorkItem: DispatchWorkItem?
    @State private var dragOffset: CGSize = .zero

    private var alignment: Alignment {
        store.layoutStyle == .top ? .topLeading : .bottomLeading
    }

    private var idleOpacity: Double {
        if isHovering { return 1.0 }
        return store.bubbleHasContentUnderneath ? 0.28 : 0.90
    }

    var body: some View {
        ZStack(alignment: alignment) {
            Color.clear
            if store.bubbleTucked {
                // Ultra-thin edge sliver when user tucks the bubble aside to read/click text underneath
                Capsule()
                    .fill(Color(red: 0.88, green: 0.31, blue: 0.24).opacity(isHovering ? 0.95 : 0.45))
                    .frame(width: store.layoutStyle == .top ? 36 : 8, height: store.layoutStyle == .top ? 8 : 36)
                    .padding(.leading, store.layoutStyle == .top ? 82 : 6)
                    .padding(.top, store.layoutStyle == .top ? 8 : 0)
                    .padding(.bottom, store.layoutStyle == .top ? 0 : 28)
                    .onHover { hovering in
                        isHovering = hovering
                        if hovering {
                            withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                                store.bubbleTucked = false
                            }
                        }
                    }
                    .onTapGesture {
                        withAnimation(.spring(response: 0.32, dampingFraction: 0.84)) {
                            store.expandChrome()
                        }
                    }
                    .help("悬停或点击恢复气泡 / 状态栏")
            } else {
                HStack(spacing: 7) {
                    Circle()
                        .fill(Color(red: 0.88, green: 0.31, blue: 0.24))
                        .frame(width: 7, height: 7)
                    Text("Hydrogen")
                        .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                        .foregroundColor(.primary)
                        .lineLimit(1)
                    Image(systemName: store.layoutStyle == .top ? "chevron.down" : "sidebar.left")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundColor(.secondary)
                }
                .padding(.horizontal, 12)
                .frame(height: 32)
                .macLiquidGlass(in: Capsule(), interactive: true)
                .shadow(color: Color.black.opacity(store.bubbleHasContentUnderneath && !isHovering ? 0.04 : 0.14), radius: 10, x: 0, y: 4)
                .opacity(idleOpacity)
                .scaleEffect(isHovering ? 1.04 : 1.0)
                .offset(dragOffset)
                .animation(.easeInOut(duration: 0.22), value: idleOpacity)
                .animation(.spring(response: 0.25, dampingFraction: 0.8), value: isHovering)
                .padding(.leading, store.layoutStyle == .top ? 76 : 16)
                .padding(.top, store.layoutStyle == .top ? 10 : 0)
                .padding(.bottom, store.layoutStyle == .top ? 0 : 16)
                .onHover { hovering in
                    isHovering = hovering
                    hoverWorkItem?.cancel()
                    if hovering {
                        let work = DispatchWorkItem {
                            withAnimation(.spring(response: 0.24, dampingFraction: 0.88)) {
                                dragOffset = .zero
                                store.expandChrome()
                            }
                        }
                        hoverWorkItem = work
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18, execute: work)
                    }
                }
                .onTapGesture {
                    hoverWorkItem?.cancel()
                    withAnimation(.spring(response: 0.24, dampingFraction: 0.88)) {
                        dragOffset = .zero
                        store.expandChrome()
                    }
                }
                .gesture(
                    DragGesture()
                        .onChanged { value in
                            hoverWorkItem?.cancel()
                            dragOffset = value.translation
                        }
                )
                .contextMenu {
                    Button("展开状态栏") {
                        withAnimation(.spring(response: 0.24, dampingFraction: 0.88)) {
                            dragOffset = .zero
                            store.expandChrome()
                        }
                    }
                    Button("临时贴边隐藏（不挡下方文字）") {
                        hoverWorkItem?.cancel()
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                            store.bubbleTucked = true
                        }
                    }
                    Divider()
                    Button("关闭自动微缩状态栏") {
                        store.autoCollapseChrome = false
                    }
                }
                .help("轻放鼠标展开状态栏 · 可拖动移开 · 右键可贴边隐藏不挡文字")
            }
        }
        .allowsHitTesting(true)
    }
}
