import Foundation

/// 轻量 WebExtensions / Chrome 扩展兼容管理器：
/// - 支持：解压文件夹（含 manifest.json，自动兼容一层嵌套）、.crx (CRX2/CRX3 自动剥头解压)、.zip、单个 .js / .user.js / .css
/// - 支持：注入轻量 chrome.* / browser.* API 兼容层（storage / runtime / i18n）与弹出菜单 HTML (action.default_popup)
/// - 边界：依赖 Chromium 底层特权 API（如 chrome.webRequest 拦截、常驻 Service Worker、nativeMessaging）的扩展仍需 Chrome 内核
@MainActor
final class ExtensionManager: ObservableObject {
    @Published var extensions: [BrowserExtension] = []
    private let storage = StorageService.shared

    init() {
        extensions = storage.loadExtensions()
    }

    func installExtension(from selectedURL: URL) throws {
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: selectedURL.path, isDirectory: &isDir) else {
            throw NSError(domain: "ExtensionManager", code: 1, userInfo: [NSLocalizedDescriptionKey: "所选路径不存在"])
        }

        if isDir.boolValue {
            try installUnpackedExtension(from: selectedURL)
            return
        }

        let ext = selectedURL.pathExtension.lowercased()
        switch ext {
        case "crx", "zip":
            try installArchiveExtension(from: selectedURL)
        case "js", "css":
            try installStandaloneScript(from: selectedURL)
        default:
            throw NSError(
                domain: "ExtensionManager",
                code: 2,
                userInfo: [NSLocalizedDescriptionKey: "支持选择：已解压文件夹、.crx / .zip 扩展包，或单个 .js / .user.js / .css 文件。"]
            )
        }
    }

    /// 解析 Chrome .crx (CRX2/CRX3) 或标准 .zip，自动剥离 CRX 头部并解压安装
    private func installArchiveExtension(from archiveURL: URL) throws {
        let fm = FileManager.default
        let rawData = try Data(contentsOf: archiveURL)
        let zipData: Data

        if rawData.count > 16,
           rawData[0] == 0x43, rawData[1] == 0x72, rawData[2] == 0x32, rawData[3] == 0x34 { // "Cr24"
            let version = rawData.subdata(in: 4..<8).withUnsafeBytes { $0.load(as: UInt32.self).littleEndian }
            if version == 3 && rawData.count > 12 {
                let headerSize = Int(rawData.subdata(in: 8..<12).withUnsafeBytes { $0.load(as: UInt32.self).littleEndian })
                let zipStart = 12 + headerSize
                guard zipStart < rawData.count else {
                    throw NSError(domain: "ExtensionManager", code: 10, userInfo: [NSLocalizedDescriptionKey: "CRX3 文件头解析失败"])
                }
                zipData = rawData.subdata(in: zipStart..<rawData.count)
            } else if version == 2 && rawData.count > 16 {
                let pubLen = Int(rawData.subdata(in: 8..<12).withUnsafeBytes { $0.load(as: UInt32.self).littleEndian })
                let sigLen = Int(rawData.subdata(in: 12..<16).withUnsafeBytes { $0.load(as: UInt32.self).littleEndian })
                let zipStart = 16 + pubLen + sigLen
                guard zipStart < rawData.count else {
                    throw NSError(domain: "ExtensionManager", code: 11, userInfo: [NSLocalizedDescriptionKey: "CRX2 文件头解析失败"])
                }
                zipData = rawData.subdata(in: zipStart..<rawData.count)
            } else {
                throw NSError(domain: "ExtensionManager", code: 12, userInfo: [NSLocalizedDescriptionKey: "不支持的 CRX 版本：v\(version)"])
            }
        } else {
            zipData = rawData
        }

        let tempDir = fm.temporaryDirectory.appendingPathComponent("hydrogen_ext_\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tempDir) }

        let tempZip = tempDir.appendingPathComponent("ext.zip")
        try zipData.write(to: tempZip)
        let unpackDir = tempDir.appendingPathComponent("unpacked", isDirectory: true)
        try fm.createDirectory(at: unpackDir, withIntermediateDirectories: true)

        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        p.arguments = ["-q", "-o", tempZip.path, "-d", unpackDir.path]
        p.standardOutput = Pipe()
        p.standardError = Pipe()
        try p.run()
        p.waitUntilExit()
        guard p.terminationStatus == 0 || p.terminationStatus == 1 else {
            throw NSError(domain: "ExtensionManager", code: 13, userInfo: [NSLocalizedDescriptionKey: "解压扩展包失败，请确认 .crx/.zip 未损坏"])
        }

        try installUnpackedExtension(from: unpackDir)
    }

    func installStandaloneScript(from fileURL: URL) throws {
        let extName = fileURL.pathExtension.lowercased()
        let content = try String(contentsOf: fileURL, encoding: .utf8)
        let baseName = fileURL.deletingPathExtension().lastPathComponent
        let id = "script-" + baseName.lowercased().replacingOccurrences(of: " ", with: "-")
        let destFolder = storage.extensionsDirectoryURL.appendingPathComponent(id, isDirectory: true)
        let fm = FileManager.default
        if fm.fileExists(atPath: destFolder.path) { try fm.removeItem(at: destFolder) }
        try fm.createDirectory(at: destFolder, withIntermediateDirectories: true)
        try content.write(to: destFolder.appendingPathComponent(fileURL.lastPathComponent), atomically: true, encoding: .utf8)

        let ext = BrowserExtension(
            id: id,
            name: baseName,
            version: "1.0.0",
            description: extName == "css" ? "独立 CSS 样式插件" : "独立 JS 脚本插件",
            folderPath: destFolder.path,
            isEnabled: true,
            jsFiles: extName == "js" ? [fileURL.lastPathComponent] : [],
            cssFiles: extName == "css" ? [fileURL.lastPathComponent] : [],
            matches: ["<all_urls>"],
            popupFile: nil
        )
        extensions.removeAll { $0.id == id }
        extensions.append(ext)
        storage.saveExtensions(extensions)
    }

    func installUnpackedExtension(from folderURL: URL) throws {
        let fm = FileManager.default
        var targetFolder = folderURL
        var manifestURL = folderURL.appendingPathComponent("manifest.json")

        if !fm.fileExists(atPath: manifestURL.path),
           let children = try? fm.contentsOfDirectory(at: folderURL, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]) {
            for child in children {
                let nested = child.appendingPathComponent("manifest.json")
                if fm.fileExists(atPath: nested.path) {
                    targetFolder = child
                    manifestURL = nested
                    break
                }
            }
        }

        guard let data = try? Data(contentsOf: manifestURL),
              let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw NSError(
                domain: "ExtensionManager",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "未找到有效的 manifest.json。支持选择已解压目录、.crx/.zip 包，或单个 .js/.css 脚本。"]
            )
        }

        let name = (json["name"] as? String) ?? targetFolder.lastPathComponent
        let version = (json["version"] as? String) ?? "1.0.0"
        let description = (json["description"] as? String) ?? "Chrome / WebExtensions 兼容插件"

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

        // 读取 MV3 action.default_popup 或 MV2 browser_action.default_popup
        var popupFile: String? = nil
        if let action = json["action"] as? [String: Any], let p = action["default_popup"] as? String, !p.isEmpty {
            popupFile = p
        } else if let ba = json["browser_action"] as? [String: Any], let p = ba["default_popup"] as? String, !p.isEmpty {
            popupFile = p
        }

        if jsFiles.isEmpty && cssFiles.isEmpty && popupFile == nil {
            throw NSError(
                domain: "ExtensionManager",
                code: 3,
                userInfo: [NSLocalizedDescriptionKey: "该扩展仅含后台 Service Worker 或 Chromium 特权 API，不含可注入的 content_scripts 或弹窗 UI，必须依赖 Chrome 内核运行。"]
            )
        }

        let id = name.lowercased().replacingOccurrences(of: " ", with: "-").replacingOccurrences(of: "__", with: "")
        let destFolder = storage.extensionsDirectoryURL.appendingPathComponent(id, isDirectory: true)
        if fm.fileExists(atPath: destFolder.path) { try fm.removeItem(at: destFolder) }
        try fm.copyItem(at: targetFolder, to: destFolder)

        let ext = BrowserExtension(
            id: id,
            name: name,
            version: version,
            description: description,
            folderPath: destFolder.path,
            isEnabled: true,
            jsFiles: jsFiles,
            cssFiles: cssFiles,
            matches: matches.isEmpty ? ["<all_urls>"] : matches,
            popupFile: popupFile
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

    /// 为插件构建带轻量 chrome.* / browser.* API Polyfill 的注入代码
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
            if !ext.jsFiles.isEmpty {
                combinedJS += "\n" + Self.makeChromePolyfill(extID: ext.id, extName: ext.name, extVersion: ext.version)
                for jsFile in ext.jsFiles {
                    if let content = try? String(contentsOf: base.appendingPathComponent(jsFile), encoding: .utf8) {
                        combinedJS += "\n// \(ext.name): \(jsFile)\n" + content
                    }
                }
            }
        }
        return (combinedCSS, combinedJS)
    }

    static func makeChromePolyfill(extID: String, extName: String, extVersion: String) -> String {
        let idJSON = jsonQuote(extID)
        let nameJSON = jsonQuote(extName)
        let verJSON = jsonQuote(extVersion)
        return """
        (function() {
          var prefix = "hydrogen_ext_" + \(idJSON) + "_";
          var listeners = [];
          function makeStorageArea() {
            return {
              get: function(keys, cb) {
                var res = {};
                if (!keys) {
                  for (var i = 0; i < localStorage.length; i++) {
                    var k = localStorage.key(i);
                    if (k && k.indexOf(prefix) === 0) {
                      try { res[k.slice(prefix.length)] = JSON.parse(localStorage.getItem(k)); } catch (e) {}
                    }
                  }
                } else if (typeof keys === "string") {
                  try { var v = localStorage.getItem(prefix + keys); if (v !== null) res[keys] = JSON.parse(v); } catch (e) {}
                } else if (Array.isArray(keys)) {
                  keys.forEach(function(k) {
                    try { var v = localStorage.getItem(prefix + k); if (v !== null) res[k] = JSON.parse(v); } catch (e) {}
                  });
                } else if (typeof keys === "object") {
                  Object.keys(keys).forEach(function(k) {
                    try { var v = localStorage.getItem(prefix + k); res[k] = (v !== null) ? JSON.parse(v) : keys[k]; } catch (e) { res[k] = keys[k]; }
                  });
                }
                if (typeof cb === "function") cb(res);
                return Promise.resolve(res);
              },
              set: function(items, cb) {
                if (items && typeof items === "object") {
                  Object.keys(items).forEach(function(k) {
                    try { localStorage.setItem(prefix + k, JSON.stringify(items[k])); } catch (e) {}
                  });
                }
                if (typeof cb === "function") cb();
                return Promise.resolve();
              },
              remove: function(keys, cb) {
                var list = Array.isArray(keys) ? keys : [keys];
                list.forEach(function(k) { try { localStorage.removeItem(prefix + k); } catch (e) {} });
                if (typeof cb === "function") cb();
                return Promise.resolve();
              },
              clear: function(cb) {
                var toDel = [];
                for (var i = 0; i < localStorage.length; i++) {
                  var k = localStorage.key(i);
                  if (k && k.indexOf(prefix) === 0) toDel.push(k);
                }
                toDel.forEach(function(k) { localStorage.removeItem(k); });
                if (typeof cb === "function") cb();
                return Promise.resolve();
              }
            };
          }
          var chromeShim = {
            runtime: {
              id: \(idJSON),
              getManifest: function() { return { name: \(nameJSON), version: \(verJSON), manifest_version: 3 }; },
              getURL: function(p) { return p || ""; },
              sendMessage: function(msg, cb) {
                var resp;
                listeners.forEach(function(fn) {
                  try { fn(msg, { id: \(idJSON) }, function(r) { resp = r; }); } catch (e) {}
                });
                if (typeof cb === "function") cb(resp);
                return Promise.resolve(resp);
              },
              onMessage: {
                addListener: function(fn) { if (typeof fn === "function") listeners.push(fn); },
                removeListener: function(fn) { listeners = listeners.filter(function(f) { return f !== fn; }); }
              },
              lastError: null
            },
            storage: { local: makeStorageArea(), sync: makeStorageArea(), session: makeStorageArea() },
            i18n: { getMessage: function(k) { return k || ""; } },
            extension: { getURL: function(p) { return p || ""; } }
          };
          if (!window.chrome) window.chrome = chromeShim;
          else {
            if (!window.chrome.runtime) window.chrome.runtime = chromeShim.runtime;
            if (!window.chrome.storage) window.chrome.storage = chromeShim.storage;
            if (!window.chrome.i18n) window.chrome.i18n = chromeShim.i18n;
            if (!window.chrome.extension) window.chrome.extension = chromeShim.extension;
          }
          if (!window.browser) window.browser = window.chrome;
        })();
        """
    }

    private static func jsonQuote(_ s: String) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: [s]),
              let raw = String(data: data, encoding: .utf8),
              raw.count >= 2 else { return "\"\"" }
        return String(raw.dropFirst().dropLast())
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
