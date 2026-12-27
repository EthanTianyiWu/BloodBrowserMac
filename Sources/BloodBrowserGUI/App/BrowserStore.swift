import Foundation
import SwiftUI

@MainActor
final class BrowserStore: ObservableObject {
    @Published var tabs: [BrowserTab] = []
    @Published var selectedTabID: UUID?
    @Published var addressBarText: String = ""
    @Published var layoutStyle: TabLayoutStyle = .sidebar
    @Published var bookmarks: [BookmarkItem] = []
    @Published var history: [HistoryEntry] = []

    @Published var showBookmarksPanel = false
    @Published var showHistoryPanel = false
    @Published var showExtensionsPanel = false
    @Published var showSettingsSheet = false
    @Published var showQuickSwitcher = false
    @Published var showFindBar = false
    @Published var findText = ""
    @Published var searchEngineTemplate = "https://duckduckgo.com/?q=%s"

    let engine = BloodEngineService()
    let updater = UpdateService()
    let extensions = ExtensionManager()
    private let storage = StorageService.shared

    init() {
        bookmarks = storage.loadBookmarks()
        history = storage.loadHistory()
        let first = BrowserTab(urlString: "blood://start", title: "起始页", engineMode: .blood)
        tabs = [first]
        selectedTabID = first.id
        addressBarText = ""

        Task {
            await engine.refreshVersion()
            engine.startDaemonIfNeeded()
            updater.performStartupCheckIfDue(engine: engine)
        }
    }

    var activeTab: BrowserTab? {
        guard let id = selectedTabID else { return tabs.first }
        return tabs.first { $0.id == id } ?? tabs.first
    }

    func selectTab(_ id: UUID) {
        selectedTabID = id
        if let tab = tabs.first(where: { $0.id == id }) {
            addressBarText = tab.urlString
        }
    }

    func newTab(url: String = "blood://start", engineMode: EngineMode = .blood) {
        let tab = BrowserTab(urlString: url, title: "新标签页", engineMode: engineMode)
        tabs.append(tab)
        selectedTabID = tab.id
        addressBarText = url
        if url != "blood://start" {
            Task {
                await loadTabContent(tabID: tab.id, urlString: url, recordHistory: false)
            }
        }
    }

    func goHome() {
        guard let id = activeTab?.id, let idx = tabs.firstIndex(where: { $0.id == id }) else { return }
        tabs[idx].urlString = "blood://start"
        tabs[idx].title = "起始页"
        tabs[idx].isLoading = false
        tabs[idx].lastError = nil
        addressBarText = ""
    }

    func closeTab(_ id: UUID) {
        guard tabs.count > 1 else {
            // 至少保留一个标签页
            if let idx = tabs.firstIndex(where: { $0.id == id }) {
                tabs[idx].urlString = "https://example.com"
                tabs[idx].title = "新标签页"
                addressBarText = "https://example.com"
            }
            return
        }
        guard let idx = tabs.firstIndex(where: { $0.id == id }) else { return }
        tabs.remove(at: idx)
        if selectedTabID == id {
            let nextIdx = max(0, idx - 1)
            selectTab(tabs[nextIdx].id)
        }
    }

    func togglePin(_ id: UUID) {
        guard let idx = tabs.firstIndex(where: { $0.id == id }) else { return }
        tabs[idx].isPinned.toggle()
        tabs.sort { $0.isPinned && !$1.isPinned }
    }

    func toggleEngineModeForActiveTab() {
        guard let id = activeTab?.id,
              let idx = tabs.firstIndex(where: { $0.id == id }) else { return }
        tabs[idx].engineMode = (tabs[idx].engineMode == .blood) ? .webkit : .blood
        let url = tabs[idx].urlString
        Task {
            await loadTabContent(tabID: id, urlString: url, recordHistory: false)
        }
    }

    func setDisplayMode(_ mode: RenderDisplayMode) {
        guard let id = activeTab?.id,
              let idx = tabs.firstIndex(where: { $0.id == id }) else { return }
        tabs[idx].displayMode = mode
    }

    func navigateActiveTab(input: String) {
        let resolved = normalizeOmniboxInput(input)
        addressBarText = resolved
        guard let id = activeTab?.id else { return }
        Task {
            await loadTabContent(tabID: id, urlString: resolved, recordHistory: true)
        }
    }

    func reloadActiveTab() {
        guard let tab = activeTab else { return }
        Task {
            await loadTabContent(tabID: tab.id, urlString: tab.urlString, recordHistory: false)
        }
    }

    func goBack() {
        guard let id = activeTab?.id,
              let idx = tabs.firstIndex(where: { $0.id == id }),
              tabs[idx].canGoBack else { return }
        tabs[idx].historyIndex -= 1
        let target = tabs[idx].historyStack[tabs[idx].historyIndex]
        addressBarText = target
        Task {
            await loadTabContent(tabID: id, urlString: target, recordHistory: false, pushHistory: false)
        }
    }

    func goForward() {
        guard let id = activeTab?.id,
              let idx = tabs.firstIndex(where: { $0.id == id }),
              tabs[idx].canGoForward else { return }
        tabs[idx].historyIndex += 1
        let target = tabs[idx].historyStack[tabs[idx].historyIndex]
        addressBarText = target
        Task {
            await loadTabContent(tabID: id, urlString: target, recordHistory: false, pushHistory: false)
        }
    }

    func addBookmarkForActiveTab() {
        guard let tab = activeTab else { return }
        if bookmarks.contains(where: { $0.url == tab.urlString }) { return }
        bookmarks.insert(BookmarkItem(title: tab.title, url: tab.urlString), at: 0)
        storage.saveBookmarks(bookmarks)
    }

    func removeBookmark(_ id: UUID) {
        bookmarks.removeAll { $0.id == id }
        storage.saveBookmarks(bookmarks)
    }

    func clearHistory() {
        history.removeAll()
        storage.saveHistory(history)
    }

    private func loadTabContent(
        tabID: UUID,
        urlString: String,
        recordHistory: Bool,
        pushHistory: Bool = true
    ) async {
        guard let idx = tabs.firstIndex(where: { $0.id == tabID }) else { return }
        tabs[idx].isLoading = true
        tabs[idx].urlString = urlString
        tabs[idx].lastError = nil

        if pushHistory {
            let cur = tabs[idx].historyIndex
            if cur >= 0 && cur < tabs[idx].historyStack.count - 1 {
                tabs[idx].historyStack = Array(tabs[idx].historyStack.prefix(cur + 1))
            }
            if tabs[idx].historyStack.last != urlString {
                tabs[idx].historyStack.append(urlString)
                tabs[idx].historyIndex = tabs[idx].historyStack.count - 1
            }
        }

        let mode = tabs[idx].engineMode
        if urlString == "blood://start" {
            if let i = tabs.firstIndex(where: { $0.id == tabID }) {
                tabs[i].title = "起始页"
                tabs[i].isLoading = false
            }
            return
        }
        if mode == .blood {
            do {
                let rawHTML = try await engine.fetchHTML(url: urlString)
                if let i = tabs.firstIndex(where: { $0.id == tabID }) {
                    tabs[i].renderedHTML = rawHTML
                    tabs[i].title = extractTitle(from: rawHTML) ?? (URL(string: urlString)?.host ?? urlString)
                    tabs[i].markdownContent = stripToReadableText(rawHTML)
                    tabs[i].isLoading = false
                    if recordHistory {
                        appendHistory(title: tabs[i].title, url: urlString)
                    }
                }
            } catch {
                if let i = tabs.firstIndex(where: { $0.id == tabID }) {
                    tabs[i].lastError = error.localizedDescription
                    tabs[i].isLoading = false
                }
            }
        } else {
            // WebKit 模式由 WebContentView 直接加载
            if let i = tabs.firstIndex(where: { $0.id == tabID }) {
                tabs[i].title = URL(string: urlString)?.host ?? urlString
                tabs[i].isLoading = false
                if recordHistory {
                    appendHistory(title: tabs[i].title, url: urlString)
                }
            }
        }
    }

    private func appendHistory(title: String, url: String) {
        history.insert(HistoryEntry(title: title, url: url), at: 0)
        storage.saveHistory(history)
    }

    private func normalizeOmniboxInput(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "https://example.com" }
        if trimmed.hasPrefix("http://") || trimmed.hasPrefix("https://") {
            return trimmed
        }
        if !trimmed.contains(" ") && trimmed.contains(".") {
            return "https://\(trimmed)"
        }
        let encoded = trimmed.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? trimmed
        return searchEngineTemplate.replacingOccurrences(of: "%s", with: encoded)
    }

    private func extractTitle(from html: String) -> String? {
        guard let rangeStart = html.range(of: "<title", options: .caseInsensitive),
              let closeAngle = html[rangeStart.upperBound...].range(of: ">"),
              let rangeEnd = html[closeAngle.upperBound...].range(of: "</title>", options: .caseInsensitive) else {
            return nil
        }
        let title = String(html[closeAngle.upperBound..<rangeEnd.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
        return title.isEmpty ? nil : title
    }

    private func stripToReadableText(_ html: String) -> String {
        var text = html
        let patterns = [
            "<script[\\s\\S]*?</script>",
            "<style[\\s\\S]*?</style>",
            "<[^>]+>"
        ]
        for pattern in patterns {
            if let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) {
                text = regex.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: " ")
            }
        }
        return text
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }
}
