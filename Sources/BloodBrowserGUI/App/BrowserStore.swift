import Foundation
import SwiftUI
import WebKit

struct PendingPasswordPrompt: Identifiable, Equatable {
    let id = UUID()
    let domain: String
    let username: String
    let password: String
}

@MainActor
final class BrowserStore: ObservableObject {
    @Published var tabs: [BrowserTab] = []
    @Published var selectedTabID: UUID? {
        didSet {
            if let id = selectedTabID {
                UserDefaults.standard.set(id.uuidString, forKey: Self.activeTabKey)
            }
        }
    }
    @Published var addressBarText: String = ""
    @Published var layoutStyle: TabLayoutStyle {
        didSet {
            UserDefaults.standard.set(layoutStyle.rawValue, forKey: Self.layoutKey)
            expandChrome()
        }
    }
    @Published var smartDarkMode: Bool {
        didSet { UserDefaults.standard.set(smartDarkMode, forKey: Self.smartDarkKey) }
    }
    @Published var adBlockEnabled: Bool {
        didSet { UserDefaults.standard.set(adBlockEnabled, forKey: Self.adBlockKey) }
    }
    @Published var highRefreshRateEnabled: Bool {
        didSet { UserDefaults.standard.set(highRefreshRateEnabled, forKey: Self.highRefreshKey) }
    }
    @Published var httpsOnlyMode: Bool {
        didSet { UserDefaults.standard.set(httpsOnlyMode, forKey: Self.httpsOnlyKey) }
    }
    @Published var silentEngineRouting: Bool {
        didSet { UserDefaults.standard.set(silentEngineRouting, forKey: Self.silentRoutingKey) }
    }
    @Published var autoCollapseChrome: Bool {
        didSet {
            UserDefaults.standard.set(autoCollapseChrome, forKey: Self.autoCollapseKey)
            if !autoCollapseChrome { expandChrome() }
        }
    }
    @Published var isChromeCollapsed: Bool = false
    @Published var bubbleHasContentUnderneath: Bool = false
    @Published var bubbleTucked: Bool = false
    @Published var searchEnginePreset: SearchEnginePreset {
        didSet { UserDefaults.standard.set(searchEnginePreset.rawValue, forKey: Self.searchPresetKey) }
    }
    @Published var customSearchTemplate: String {
        didSet { UserDefaults.standard.set(customSearchTemplate, forKey: Self.customSearchKey) }
    }
    @Published var bookmarks: [BookmarkItem] = []
    @Published var history: [HistoryEntry] = []

    @Published var showBookmarksPanel = false
    @Published var showHistoryPanel = false
    @Published var showExtensionsPanel = false
    @Published var showPasswordsPanel = false
    @Published var showSettingsSheet = false
    @Published var showQuickSwitcher = false
    @Published var pendingPasswordPrompt: PendingPasswordPrompt? = nil
    @Published var activePopupExtension: BrowserExtension? = nil
    @Published var statusToast: String? = nil

    let engine = BloodEngineService()
    let updater = UpdateService()
    let extensions = ExtensionManager()
    let vault = PasswordVaultService()
    private let storage = StorageService.shared

    private static let layoutKey = "pref.layoutStyle"
    private static let searchPresetKey = "pref.searchPreset"
    private static let customSearchKey = "pref.customSearchTemplate"
    private static let activeTabKey = "session.activeTabID"
    private static let autoCollapseKey = "pref.autoCollapseChrome"
    private static let smartDarkKey = "pref.smartDarkMode"
    private static let adBlockKey = "pref.adBlockEnabled"
    private static let highRefreshKey = "pref.highRefreshRateEnabled"
    private static let httpsOnlyKey = "pref.httpsOnlyMode"
    private static let silentRoutingKey = "pref.silentEngineRouting"

    var effectiveSearchTemplate: String {
        if let presetURL = searchEnginePreset.template {
            return presetURL
        }
        let custom = customSearchTemplate.trimmingCharacters(in: .whitespacesAndNewlines)
        return custom.isEmpty ? "https://www.google.com/search?q=%s" : custom
    }

    init() {
        let savedLayout = UserDefaults.standard.string(forKey: Self.layoutKey) ?? TabLayoutStyle.sidebar.rawValue
        layoutStyle = TabLayoutStyle(rawValue: savedLayout) ?? .sidebar
        autoCollapseChrome = UserDefaults.standard.object(forKey: Self.autoCollapseKey) as? Bool ?? true
        smartDarkMode = UserDefaults.standard.object(forKey: Self.smartDarkKey) as? Bool ?? true
        adBlockEnabled = UserDefaults.standard.object(forKey: Self.adBlockKey) as? Bool ?? true
        highRefreshRateEnabled = UserDefaults.standard.object(forKey: Self.highRefreshKey) as? Bool ?? true
        httpsOnlyMode = UserDefaults.standard.object(forKey: Self.httpsOnlyKey) as? Bool ?? true
        silentEngineRouting = UserDefaults.standard.object(forKey: Self.silentRoutingKey) as? Bool ?? true

        let savedPreset = UserDefaults.standard.string(forKey: Self.searchPresetKey) ?? SearchEnginePreset.google.rawValue
        searchEnginePreset = SearchEnginePreset(rawValue: savedPreset) ?? .google

        customSearchTemplate = UserDefaults.standard.string(forKey: Self.customSearchKey) ?? "https://www.google.com/search?q=%s"

        bookmarks = storage.loadBookmarks()
        history = storage.loadHistory()

        // 恢复上次关闭前的标签页会话
        let savedTabs = storage.loadTabs()
        if savedTabs.isEmpty {
            let first = BrowserTab(urlString: "blood://start", title: "起始页", engineMode: .webkit)
            tabs = [first]
            selectedTabID = first.id
            addressBarText = ""
        } else {
            tabs = savedTabs.map { p in
                let t = BrowserTab(id: p.id, urlString: p.urlString, title: p.title, isPinned: p.isPinned, engineMode: p.engineMode)
                return t
            }
            if let rawID = UserDefaults.standard.string(forKey: Self.activeTabKey),
               let uuid = UUID(uuidString: rawID),
               tabs.contains(where: { $0.id == uuid }) {
                selectedTabID = uuid
            } else {
                selectedTabID = tabs.first?.id
            }
            addressBarText = (activeTab?.isStartPage == true) ? "" : (activeTab?.urlString ?? "")
        }

        updater.onKernelUpdated = { [weak self] in
            self?.reloadActiveTab()
        }

        Task {
            await engine.refreshVersion()
            if !updater.installedReleaseTag.isEmpty && (engine.installedVersion == "已安装" || engine.installedVersion.isEmpty) {
                engine.installedVersion = updater.installedReleaseTag
            }
            engine.startDaemonIfNeeded()
            updater.performStartupCheckIfDue(engine: engine)
        }
    }

    var activeTab: BrowserTab? {
        guard let id = selectedTabID else { return tabs.first }
        return tabs.first { $0.id == id } ?? tabs.first
    }

    func collapseChrome() {
        guard autoCollapseChrome, activeTab?.isStartPage == false, activeTab?.lastError == nil else { return }
        if !isChromeCollapsed {
            isChromeCollapsed = true
        }
    }

    func handleDetectedPassword(domain: String, username: String, password: String) {
        let cleanDomain = domain.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let cleanUser = username.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanDomain.isEmpty, !password.isEmpty else { return }
        if let existing = vault.credentials.first(where: { $0.domain == cleanDomain && $0.username == cleanUser }),
           vault.readPassword(for: existing) == password {
            return // 已有相同密码，不重复弹窗
        }
        pendingPasswordPrompt = PendingPasswordPrompt(domain: cleanDomain, username: cleanUser, password: password)
    }

    func confirmSavePendingPassword() {
        guard let p = pendingPasswordPrompt else { return }
        try? vault.saveCredential(domain: p.domain, username: p.username, password: p.password)
        pendingPasswordPrompt = nil
    }

    func dismissPendingPassword() {
        pendingPasswordPrompt = nil
    }

    func showToast(_ text: String) {
        statusToast = text
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.6) { [weak self] in
            if self?.statusToast == text { self?.statusToast = nil }
        }
    }

    func installActivePageAsApp() {
        guard let tab = activeTab, !tab.isStartPage else { return }
        installWebApp(title: tab.title, urlString: tab.urlString)
    }

    func installWebApp(title: String, urlString: String) {
        do {
            let appURL = try WebAppInstaller.install(title: title, urlString: urlString)
            showToast("已安装应用：\(appURL.deletingPathExtension().lastPathComponent)（~/Applications）")
        } catch {
            showToast("安装失败：\(error.localizedDescription)")
        }
    }

    func expandChrome() {
        bubbleTucked = false
        if isChromeCollapsed {
            isChromeCollapsed = false
        }
    }

    func selectTab(_ id: UUID) {
        selectedTabID = id
        if let tab = tabs.first(where: { $0.id == id }) {
            addressBarText = tab.isStartPage ? "" : tab.urlString
            if tab.isStartPage { expandChrome() }
        }
    }

    func newTab(url: String = "blood://start", engineMode: EngineMode = .webkit) {
        let tab = BrowserTab(urlString: url, title: url == "blood://start" ? "起始页" : "新标签页", engineMode: engineMode)
        tabs.append(tab)
        selectedTabID = tab.id
        addressBarText = url == "blood://start" ? "" : url
        storage.saveTabs(tabs)
        if url != "blood://start" {
            Task { await loadTabContent(tabID: tab.id, urlString: url, recordHistory: false) }
        }
    }

    func goHome() {
        guard let id = activeTab?.id, let idx = tabs.firstIndex(where: { $0.id == id }) else { return }
        tabs[idx].urlString = "blood://start"
        tabs[idx].title = "起始页"
        tabs[idx].isLoading = false
        tabs[idx].lastError = nil
        addressBarText = ""
        expandChrome()
        storage.saveTabs(tabs)
    }

    func closeTab(_ id: UUID) {
        guard tabs.count > 1 else {
            goHome()
            return
        }
        guard let idx = tabs.firstIndex(where: { $0.id == id }) else { return }
        tabs.remove(at: idx)
        if selectedTabID == id {
            let nextIdx = max(0, idx - 1)
            selectTab(tabs[nextIdx].id)
        }
        storage.saveTabs(tabs)
    }

    func togglePin(_ id: UUID) {
        guard let idx = tabs.firstIndex(where: { $0.id == id }) else { return }
        tabs[idx].isPinned.toggle()
        tabs.sort { $0.isPinned && !$1.isPinned }
        storage.saveTabs(tabs)
    }

    func toggleEngineModeForActiveTab() {
        guard let id = activeTab?.id, let idx = tabs.firstIndex(where: { $0.id == id }) else { return }
        tabs[idx].engineMode = (tabs[idx].engineMode == .blood) ? .webkit : .blood
        let url = tabs[idx].urlString
        storage.saveTabs(tabs)
        if url != "blood://start" {
            Task { await loadTabContent(tabID: id, urlString: url, recordHistory: false) }
        }
    }

    func setDisplayMode(_ mode: RenderDisplayMode) {
        guard let id = activeTab?.id, let idx = tabs.firstIndex(where: { $0.id == id }) else { return }
        tabs[idx].displayMode = mode
    }

    func navigateActiveTab(input: String) {
        let resolved = normalizeOmniboxInput(input)
        addressBarText = resolved == "blood://start" ? "" : resolved
        guard let id = activeTab?.id else { return }
        Task { await loadTabContent(tabID: id, urlString: resolved, recordHistory: true) }
    }

    func reloadActiveTab() {
        guard let tab = activeTab, !tab.isStartPage else { return }
        Task { await loadTabContent(tabID: tab.id, urlString: tab.urlString, recordHistory: false) }
    }

    func goBack() {
        guard let id = activeTab?.id, let idx = tabs.firstIndex(where: { $0.id == id }), tabs[idx].canGoBack else { return }
        tabs[idx].historyIndex -= 1
        let target = tabs[idx].historyStack[tabs[idx].historyIndex]
        addressBarText = target == "blood://start" ? "" : target
        Task { await loadTabContent(tabID: id, urlString: target, recordHistory: false, pushHistory: false) }
    }

    func goForward() {
        guard let id = activeTab?.id, let idx = tabs.firstIndex(where: { $0.id == id }), tabs[idx].canGoForward else { return }
        tabs[idx].historyIndex += 1
        let target = tabs[idx].historyStack[tabs[idx].historyIndex]
        addressBarText = target == "blood://start" ? "" : target
        Task { await loadTabContent(tabID: id, urlString: target, recordHistory: false, pushHistory: false) }
    }

    func addBookmarkForActiveTab() {
        guard let tab = activeTab, !tab.isStartPage else { return }
        if bookmarks.contains(where: { $0.url == tab.urlString }) { return }
        bookmarks.insert(BookmarkItem(title: tab.title, url: tab.urlString, showOnStartPage: true), at: 0)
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

    func clearCookiesAndCache(completion: @escaping () -> Void) {
        let store = WKWebsiteDataStore.default()
        let types = WKWebsiteDataStore.allWebsiteDataTypes()
        store.fetchDataRecords(ofTypes: types) { records in
            store.removeData(ofTypes: types, for: records) {
                DispatchQueue.main.async { completion() }
            }
        }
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

        storage.saveTabs(tabs)

        if urlString == "blood://start" {
            if let i = tabs.firstIndex(where: { $0.id == tabID }) {
                tabs[i].title = "起始页"
                tabs[i].isLoading = false
            }
            return
        }

        var mode = tabs[idx].engineMode
        let lowerURL = urlString.lowercased()
        let needsWebKit = lowerURL.contains("google.com/search")
            || lowerURL.contains("google.com/sorry")
            || lowerURL.contains("recaptcha")
            || lowerURL.contains("challenges.cloudflare.com")
            || lowerURL.contains("accounts.google.com")
            || lowerURL.contains("youtube.com")
            || lowerURL.contains("bilibili.com")
            || lowerURL.contains("vimeo.com")
            || lowerURL.contains("netflix.com")
            || lowerURL.contains("twitch.tv")
        if silentEngineRouting && mode == .blood && needsWebKit {
            tabs[idx].engineMode = .webkit
            mode = .webkit
        }

        if mode == .blood {
            do {
                let rawHTML = try await engine.fetchHTML(url: urlString)
                let lowerHTML = rawHTML.lowercased()
                if silentEngineRouting && (lowerHTML.contains("g-recaptcha") || lowerHTML.contains("unusual traffic") || lowerHTML.contains("cf-challenge")) {
                    if let i = tabs.firstIndex(where: { $0.id == tabID }) {
                        tabs[i].engineMode = .webkit
                        tabs[i].isLoading = false
                        storage.saveTabs(tabs)
                    }
                    return
                }
                if let i = tabs.firstIndex(where: { $0.id == tabID }) {
                    tabs[i].renderedHTML = rawHTML
                    tabs[i].title = extractTitle(from: rawHTML) ?? (URL(string: urlString)?.host ?? urlString)
                    tabs[i].markdownContent = stripToReadableText(rawHTML)
                    tabs[i].isLoading = false
                    storage.saveTabs(tabs)
                    if recordHistory { appendHistory(title: tabs[i].title, url: urlString) }
                }
            } catch {
                if let i = tabs.firstIndex(where: { $0.id == tabID }) {
                    tabs[i].lastError = error.localizedDescription
                    tabs[i].isLoading = false
                }
            }
        } else {
            if let i = tabs.firstIndex(where: { $0.id == tabID }) {
                tabs[i].title = URL(string: urlString)?.host ?? urlString
                tabs[i].isLoading = false
                storage.saveTabs(tabs)
                if recordHistory { appendHistory(title: tabs[i].title, url: urlString) }
            }
        }
    }

    private func appendHistory(title: String, url: String) {
        history.insert(HistoryEntry(title: title, url: url), at: 0)
        storage.saveHistory(history)
    }

    private func normalizeOmniboxInput(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "blood://start" }
        if trimmed.hasPrefix("http://") || trimmed.hasPrefix("https://") { return trimmed }
        if !trimmed.contains(" ") && trimmed.contains(".") { return "https://\(trimmed)" }
        let encoded = trimmed.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? trimmed
        return effectiveSearchTemplate.replacingOccurrences(of: "%s", with: encoded)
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
        for pattern in ["<script[\\s\\S]*?</script>", "<style[\\s\\S]*?</style>", "<[^>]+>"] {
            if let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) {
                text = regex.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: " ")
            }
        }
        return text.components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }.joined(separator: " ")
    }
}
