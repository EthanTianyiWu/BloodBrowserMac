import Foundation

final class StorageService {
    static let shared = StorageService()

    let appSupportURL: URL
    let binDirectoryURL: URL
    let extensionsDirectoryURL: URL
    let bookmarksURL: URL
    let historyURL: URL
    let installedExtensionStateURL: URL

    private init() {
        let fm = FileManager.default
        let base = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        appSupportURL = base.appendingPathComponent("BloodBrowserGUI", isDirectory: true)
        binDirectoryURL = appSupportURL.appendingPathComponent("bin", isDirectory: true)
        extensionsDirectoryURL = appSupportURL.appendingPathComponent("Extensions", isDirectory: true)
        bookmarksURL = appSupportURL.appendingPathComponent("bookmarks.json")
        historyURL = appSupportURL.appendingPathComponent("history.json")
        installedExtensionStateURL = appSupportURL.appendingPathComponent("extensions.json")

        for dir in [appSupportURL, binDirectoryURL, extensionsDirectoryURL] {
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        }
    }

    var localBloodBinaryURL: URL {
        binDirectoryURL.appendingPathComponent("blood-browser")
    }

    func loadBookmarks() -> [BookmarkItem] {
        load(from: bookmarksURL, defaultValue: [
            BookmarkItem(title: "Example", url: "https://example.com"),
            BookmarkItem(title: "Blood Browser GitHub", url: "https://github.com/context-dot-dev/blood-browser")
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
        }
    }
}
