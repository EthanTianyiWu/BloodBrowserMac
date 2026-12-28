import Foundation

enum EngineMode: String, Codable, CaseIterable, Identifiable {
    case blood = "blood"
    case webkit = "webkit"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .blood: return "Blood 引擎"
        case .webkit: return "WebKit 原生"
        }
    }

    var shortBadge: String {
        switch self {
        case .blood: return "B"
        case .webkit: return "W"
        }
    }
}

enum SearchEnginePreset: String, Codable, CaseIterable, Identifiable {
    case google = "google"
    case duckduckgo = "duckduckgo"
    case bing = "bing"
    case baidu = "baidu"
    case custom = "custom"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .google: return "Google"
        case .duckduckgo: return "DuckDuckGo"
        case .bing: return "Bing"
        case .baidu: return "百度"
        case .custom: return "自定义"
        }
    }

    var template: String? {
        switch self {
        case .google: return "https://www.google.com/search?q=%s"
        case .duckduckgo: return "https://duckduckgo.com/?q=%s"
        case .bing: return "https://www.bing.com/search?q=%s"
        case .baidu: return "https://www.baidu.com/s?wd=%s"
        case .custom: return nil
        }
    }
}

enum TabLayoutStyle: String, Codable, CaseIterable, Identifiable {
    case sidebar = "sidebar"
    case top = "top"

    var id: String { rawValue }
    var label: String {
        switch self {
        case .sidebar: return "左侧边栏（Search / Arc 风格）"
        case .top: return "顶部标签栏（Chrome 风格）"
        }
    }
}

enum UpdateFrequency: String, Codable, CaseIterable, Identifiable {
    case daily = "daily"
    case weekly = "weekly"
    case manual = "manual"

    var id: String { rawValue }
    var label: String {
        switch self {
        case .daily: return "每天检查一次"
        case .weekly: return "每周检查一次"
        case .manual: return "仅手动检查"
        }
    }

    var intervalSeconds: TimeInterval? {
        switch self {
        case .daily: return 24 * 60 * 60
        case .weekly: return 7 * 24 * 60 * 60
        case .manual: return nil
        }
    }
}

enum RenderDisplayMode: String, Codable, CaseIterable, Identifiable {
    case visual = "visual"
    case reader = "reader"
    case html = "html"

    var id: String { rawValue }
    var label: String {
        switch self {
        case .visual: return "渲染视图"
        case .reader: return "阅读模式"
        case .html: return "DOM/HTML"
        }
    }
}

struct BrowserTab: Identifiable, Hashable {
    let id: UUID
    var urlString: String
    var title: String
    var isPinned: Bool
    var engineMode: EngineMode
    var displayMode: RenderDisplayMode
    var isLoading: Bool
    var historyStack: [String]
    var historyIndex: Int

    var renderedHTML: String
    var markdownContent: String
    var screenshotData: Data?
    var lastError: String?

    init(
        id: UUID = UUID(),
        urlString: String = "blood://start",
        title: String = "起始页",
        isPinned: Bool = false,
        engineMode: EngineMode = .webkit,
        displayMode: RenderDisplayMode = .visual
    ) {
        self.id = id
        self.urlString = urlString
        self.title = title
        self.isPinned = isPinned
        self.engineMode = engineMode
        self.displayMode = displayMode
        self.isLoading = false
        self.historyStack = urlString.isEmpty ? [] : [urlString]
        self.historyIndex = urlString.isEmpty ? -1 : 0
        self.renderedHTML = ""
        self.markdownContent = ""
        self.screenshotData = nil
        self.lastError = nil
    }

    var isStartPage: Bool { urlString.isEmpty || urlString == "blood://start" }
    var isSecure: Bool { urlString.lowercased().hasPrefix("https://") }
    var canGoBack: Bool { historyIndex > 0 }
    var canGoForward: Bool { historyIndex >= 0 && historyIndex < historyStack.count - 1 }
}

struct PersistedTab: Codable {
    let id: UUID
    let urlString: String
    let title: String
    let isPinned: Bool
    let engineMode: EngineMode
}

struct BookmarkItem: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var title: String
    var url: String
    var showOnStartPage: Bool = true
    var createdAt: Date = Date()

    var initial: String {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if let f = t.first { return String(f).uppercased() }
        return "•"
    }
}

struct HistoryEntry: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var title: String
    var url: String
    var visitedAt: Date = Date()
}

struct SavedCredential: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var domain: String
    var username: String
    var updatedAt: Date = Date()
}

struct BrowserExtension: Identifiable, Codable, Hashable {
    var id: String
    var name: String
    var version: String
    var description: String
    var folderPath: String
    var isEnabled: Bool
    var jsFiles: [String]
    var cssFiles: [String]
    var matches: [String]
    var popupFile: String? = nil
}

struct GitHubReleaseInfo: Codable {
    let tagName: String
    let name: String?
    let htmlURL: String
    let publishedAt: String?
    let body: String?
    let assets: [Asset]

    struct Asset: Codable {
        let name: String
        let browserDownloadURL: String
        let size: Int

        enum CodingKeys: String, CodingKey {
            case name
            case browserDownloadURL = "browser_download_url"
            case size
        }
    }

    enum CodingKeys: String, CodingKey {
        case tagName = "tag_name"
        case name
        case htmlURL = "html_url"
        case publishedAt = "published_at"
        case body
        case assets
    }
}
