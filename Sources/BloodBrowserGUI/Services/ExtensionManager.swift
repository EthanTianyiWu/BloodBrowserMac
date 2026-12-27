import Foundation

/// 兼容 Manifest V3 结构的本地插件管理器（注入 JS/CSS 内容脚本到页面）
@MainActor
final class ExtensionManager: ObservableObject {
    @Published var extensions: [BrowserExtension] = []
    private let storage = StorageService.shared

    init() {
        extensions = storage.loadExtensions()
    }

    func installUnpackedExtension(from folderURL: URL) throws {
        let manifestURL = folderURL.appendingPathComponent("manifest.json")
        guard let data = try? Data(contentsOf: manifestURL),
              let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw NSError(
                domain: "ExtensionManager",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "所选文件夹中未找到有效的 manifest.json"]
            )
        }

        let name = (json["name"] as? String) ?? folderURL.lastPathComponent
        let version = (json["version"] as? String) ?? "1.0.0"
        let description = (json["description"] as? String) ?? "用户本地插件"

        var jsFiles: [String] = []
        var cssFiles: [String] = []
        var matches: [String] = []

        if let contentScripts = json["content_scripts"] as? [[String: Any]] {
            for script in contentScripts {
                if let js = script["js"] as? [String] { jsFiles.append(contentsOf: js) }
                if let css = script["css"] as? [String] { cssFiles.append(contentsOf: css) }
                if let m = script["matches"] as? [String] { matches.append(contentsOf: m) }
            }
        }

        let id = name.lowercased().replacingOccurrences(of: " ", with: "-")
        let destFolder = storage.extensionsDirectoryURL.appendingPathComponent(id, isDirectory: true)
        let fm = FileManager.default
        if fm.fileExists(atPath: destFolder.path) {
            try fm.removeItem(at: destFolder)
        }
        try fm.copyItem(at: folderURL, to: destFolder)

        let ext = BrowserExtension(
            id: id,
            name: name,
            version: version,
            description: description,
            folderPath: destFolder.path,
            isEnabled: true,
            jsFiles: jsFiles,
            cssFiles: cssFiles,
            matches: matches.isEmpty ? ["<all_urls>"] : matches
        )

        extensions.removeAll { $0.id == id }
        extensions.append(ext)
        storage.saveExtensions(extensions)
    }

    func toggleExtension(_ id: String) {
        if let idx = extensions.firstIndex(where: { $0.id == id }) {
            extensions[idx].isEnabled.toggle()
            storage.saveExtensions(extensions)
        }
    }

    func removeExtension(_ id: String) {
        if let idx = extensions.firstIndex(where: { $0.id == id }) {
            let folder = URL(fileURLWithPath: extensions[idx].folderPath)
            try? FileManager.default.removeItem(at: folder)
            extensions.remove(at: idx)
            storage.saveExtensions(extensions)
        }
    }

    /// 构建可注入到当前渲染页的 CSS 与 JS 字符串
    func buildInjectionPayload(for urlString: String) -> (css: String, js: String) {
        var combinedCSS = ""
        var combinedJS = ""
        for ext in extensions where ext.isEnabled {
            guard matchesURL(urlString, patterns: ext.matches) else { continue }
            let base = URL(fileURLWithPath: ext.folderPath)
            for cssFile in ext.cssFiles {
                if let content = try? String(contentsOf: base.appendingPathComponent(cssFile), encoding: .utf8) {
                    combinedCSS += "\n/* \(ext.name): \(cssFile) */\n" + content
                }
            }
            for jsFile in ext.jsFiles {
                if let content = try? String(contentsOf: base.appendingPathComponent(jsFile), encoding: .utf8) {
                    combinedJS += "\n// \(ext.name): \(jsFile)\n" + content
                }
            }
        }
        return (combinedCSS, combinedJS)
    }

    private func matchesURL(_ url: String, patterns: [String]) -> Bool {
        for p in patterns {
            if p == "<all_urls>" || p == "*" { return true }
            let simplified = p.replacingOccurrences(of: "*://", with: "").replacingOccurrences(of: "/*", with: "").replacingOccurrences(of: "*", with: "")
            if !simplified.isEmpty && url.localizedCaseInsensitiveContains(simplified) {
                return true
            }
        }
        return false
    }
}
