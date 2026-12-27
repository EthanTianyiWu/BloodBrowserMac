import SwiftUI

@main
struct BloodBrowserGUIApp: App {
    @StateObject private var store = BrowserStore()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(store)
                .frame(minWidth: 960, minHeight: 620)
        }
        .windowStyle(.titleBar)
        .windowToolbarStyle(.unifiedCompact)
        .commands {
            CommandMenu("标签页") {
                Button("新建标签页") { store.newTab() }
                    .keyboardShortcut("t", modifiers: .command)
                Button("关闭当前标签页") {
                    if let id = store.activeTab?.id { store.closeTab(id) }
                }
                .keyboardShortcut("w", modifiers: .command)
                Button("重新加载") { store.reloadActiveTab() }
                    .keyboardShortcut("r", modifiers: .command)
                Button("快速切换标签页") { store.showQuickSwitcher = true }
                    .keyboardShortcut("k", modifiers: .command)
                Divider()
                Button("渲染视图") { store.setDisplayMode(.visual) }
                Button("阅读模式") { store.setDisplayMode(.reader) }
                    .keyboardShortcut("r", modifiers: [.command, .shift])
                Button("查看 DOM/HTML") { store.setDisplayMode(.html) }
                Divider()
                Button("切换 Blood / WebKit 引擎") { store.toggleEngineModeForActiveTab() }
                    .keyboardShortcut("e", modifiers: [.command, .shift])
            }
            CommandMenu("浏览器") {
                Button("书签") { store.showBookmarksPanel = true }
                    .keyboardShortcut("b", modifiers: [.command, .shift])
                Button("历史记录") { store.showHistoryPanel = true }
                    .keyboardShortcut("y", modifiers: .command)
                Button("插件管理") { store.showExtensionsPanel = true }
                Divider()
                Button("设置与后端更新…") { store.showSettingsSheet = true }
                    .keyboardShortcut(",", modifiers: .command)
            }
        }
    }
}
