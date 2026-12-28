import Foundation

final class StorageService {
    static let shared = StorageService()

    let appSupportURL: URL
    let binDirectoryURL: URL
    let extensionsDirectoryURL: URL
    let bookmarksURL: URL
    let historyURL: URL
    let tabsURL: URL
    let installedExtensionStateURL: URL

    private init() {
        let fm = FileManager.default
        let base = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        appSupportURL = base.appendingPathComponent("BloodBrowserGUI", isDirectory: true)
        binDirectoryURL = appSupportURL.appendingPathComponent("bin", isDirectory: true)
        extensionsDirectoryURL = appSupportURL.appendingPathComponent("Extensions", isDirectory: true)
        bookmarksURL = appSupportURL.appendingPathComponent("bookmarks.json")
        historyURL = appSupportURL.appendingPathComponent("history.json")
        tabsURL = appSupportURL.appendingPathComponent("tabs.json")
        installedExtensionStateURL = appSupportURL.appendingPathComponent("extensions.json")

        for dir in [appSupportURL, binDirectoryURL, extensionsDirectoryURL] {
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        }
    }

    var localBloodBinaryURL: URL {
        binDirectoryURL.appendingPathComponent("blood-browser")
    }

    func loadBookmarks() -> [BookmarkItem] {
        load(from: bookmarksURL, defaultValue: [
            BookmarkItem(title: "GitHub", url: "https://github.com", showOnStartPage: true),
            BookmarkItem(title: "Google", url: "https://www.google.com", showOnStartPage: true),
            BookmarkItem(title: "Blood Browser", url: "https://github.com/context-dot-dev/blood-browser", showOnStartPage: true)
        ])
    }

    func saveBookmarks(_ items: [BookmarkItem]) {
        save(items, to: bookmarksURL)
    }

    func loadHistory() -> [HistoryEntry] {
        load(from: historyURL, defaultValue: [])
    }

    func saveHistory(_ items: [HistoryEntry]) {
        save(Array(items.prefix(500)), to: historyURL)
    }

    func loadTabs() -> [PersistedTab] {
        load(from: tabsURL, defaultValue: [])
    }

    func saveTabs(_ tabs: [BrowserTab]) {
        let payload = tabs.map {
            PersistedTab(id: $0.id, urlString: $0.urlString, title: $0.title, isPinned: $0.isPinned, engineMode: $0.engineMode)
        }
        save(payload, to: tabsURL)
    }

    func loadExtensions() -> [BrowserExtension] {
        load(from: installedExtensionStateURL, defaultValue: [])
    }

    func saveExtensions(_ items: [BrowserExtension]) {
        save(items, to: installedExtensionStateURL)
    }

    private func load<T: Decodable>(from url: URL, defaultValue: T) -> T {
        guard let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode(T.self, from: data) else {
            return defaultValue
        }
        return decoded
    }

    private func save<T: Encodable>(_ value: T, to url: URL) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(value) {
            try? data.write(to: url, options: .atomic)
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        }
    }
}
