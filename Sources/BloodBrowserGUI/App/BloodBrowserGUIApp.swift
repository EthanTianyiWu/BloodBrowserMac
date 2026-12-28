import SwiftUI
import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        AppearanceIconManager.shared.start()
    }
}

@main
struct BloodBrowserGUIApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var store = BrowserStore()

    var body: some Scene {
        WindowGroup("Hydrogen") {
            ContentView()
                .environmentObject(store)
                .frame(minWidth: 1020, minHeight: 660)
                .onOpenURL { url in
                    if url.scheme == "http" || url.scheme == "https" {
                        store.newTab(url: url.absoluteString)
                    }
                }
        }
        .windowStyle(.hiddenTitleBar)
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button("关于 Hydrogen") {
                    let credits = NSAttributedString(
                        string: "A lightweight, fast, clean, and thoughtfully designed browser with extra safety and comfort, built to please your heart.\n\nPowered by BloodBrowser (MIT License)\nhttps://github.com/context-dot-dev/blood-browser",
                        attributes: [
                            .font: NSFont.systemFont(ofSize: 11.5),
                            .foregroundColor: NSColor.secondaryLabelColor
                        ]
                    )
                    NSApp.orderFrontStandardAboutPanel(options: [
                        .applicationName: "Hydrogen",
                        .credits: credits
                    ])
                }
            }
            CommandMenu("标签页") {
                Button("新建标签页") { store.newTab() }
                    .keyboardShortcut("t", modifiers: .command)
                Button("关闭当前标签页") {
                    if let id = store.activeTab?.id { store.closeTab(id) }
                }
                .keyboardShortcut("w", modifiers: .command)
                Button("重新加载") { store.reloadActiveTab() }
                    .keyboardShortcut("r", modifiers: .command)
                Button("回到主页") { store.goHome() }
                    .keyboardShortcut("h", modifiers: [.command, .shift])
                Button("快速切换标签页") { store.showQuickSwitcher = true }
                    .keyboardShortcut("k", modifiers: .command)
                Divider()
                Button("渲染视图") { store.setDisplayMode(.visual) }
                Button("阅读模式") { store.setDisplayMode(.reader) }
                    .keyboardShortcut("r", modifiers: [.command, .shift])
                Button("查看 DOM/HTML") { store.setDisplayMode(.html) }
                Divider()
                Button("切换 BloodBrowser / WebKit 内核") { store.toggleEngineModeForActiveTab() }
                    .keyboardShortcut("e", modifiers: [.command, .shift])
            }
            CommandMenu("Hydrogen") {
                Button("收藏夹") { store.showBookmarksPanel = true }
                    .keyboardShortcut("b", modifiers: [.command, .shift])
                Button("历史记录") { store.showHistoryPanel = true }
                    .keyboardShortcut("y", modifiers: .command)
                Button("加密密码本") { store.showPasswordsPanel = true }
                    .keyboardShortcut("p", modifiers: [.command, .shift])
                Button("插件管理") { store.showExtensionsPanel = true }
                Button("将当前网页安装为应用…") { store.installActivePageAsApp() }
                    .keyboardShortcut("i", modifiers: [.command, .shift])
                Divider()
                Button("设置与内核更新…") { store.showSettingsSheet = true }
                    .keyboardShortcut(",", modifiers: .command)
            }
        }
    }
}
