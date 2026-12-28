import Foundation
import AppKit

/// 将任意网页一键打包安装为独立 macOS Web App 快捷方式（~/Applications/<Name>.app）
enum WebAppInstaller {
    static func install(title: String, urlString: String) throws -> URL {
        guard let url = URL(string: urlString),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            throw NSError(
                domain: "WebAppInstaller",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "仅支持将 http / https 网页安装为应用。"]
            )
        }

        let safeName = sanitizeAppName(title.isEmpty ? (url.host ?? "WebApp") : title)
        let appsDir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications", isDirectory: true)
        try FileManager.default.createDirectory(at: appsDir, withIntermediateDirectories: true)

        let appURL = appsDir.appendingPathComponent("\(safeName).app", isDirectory: true)
        let contentsURL = appURL.appendingPathComponent("Contents", isDirectory: true)
        let macOSURL = contentsURL.appendingPathComponent("MacOS", isDirectory: true)
        let resourcesURL = contentsURL.appendingPathComponent("Resources", isDirectory: true)

        let fm = FileManager.default
        if fm.fileExists(atPath: appURL.path) {
            try fm.removeItem(at: appURL)
        }
        try fm.createDirectory(at: macOSURL, withIntermediateDirectories: true)
        try fm.createDirectory(at: resourcesURL, withIntermediateDirectories: true)

        // 1. 生成极简启动脚本（优先用 Hydrogen 打开，否则回退系统默认浏览器）
        let escapedURL = urlString.replacingOccurrences(of: "'", with: "'\\''")
        let launcherScript = """
        #!/usr/bin/env bash
        TARGET_URL='\(escapedURL)'
        if [ -d "/Applications/Hydrogen.app" ]; then
            open -a "/Applications/Hydrogen.app" "$TARGET_URL"
        else
            open "$TARGET_URL"
        fi
        """
        let execURL = macOSURL.appendingPathComponent("launcher")
        try launcherScript.write(to: execURL, atomically: true, encoding: .utf8)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: execURL.path)

        // 2. 生成独立圆角应用图标（取网页首字母，搭配极简深炭灰 macOS 圆角矩形）
        let initial = String((safeName.first ?? "H")).uppercased()
        let icnsURL = resourcesURL.appendingPathComponent("AppIcon.icns")
        try? generateMinimalIcon(letter: initial, outICNS: icnsURL, tempRoot: resourcesURL)

        // 3. 写入 Info.plist
        let bundleSuffix = safeName.lowercased().filter { $0.isLetter || $0.isNumber }
        let plist = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0">
        <dict>
            <key>CFBundleExecutable</key>
            <string>launcher</string>
            <key>CFBundleIdentifier</key>
            <string>com.local.hydrogen.webapp.\(bundleSuffix.isEmpty ? "app" : bundleSuffix)</string>
            <key>CFBundleName</key>
            <string>\(xmlEscape(safeName))</string>
            <key>CFBundleDisplayName</key>
            <string>\(xmlEscape(safeName))</string>
            <key>CFBundleIconFile</key>
            <string>AppIcon</string>
            <key>CFBundlePackageType</key>
            <string>APPL</string>
            <key>CFBundleShortVersionString</key>
            <string>1.0</string>
            <key>LSMinimumSystemVersion</key>
            <string>14.0</string>
        </dict>
        </plist>
        """
        try plist.write(to: contentsURL.appendingPathComponent("Info.plist"), atomically: true, encoding: .utf8)

        // 在 Finder 中高亮提示用户已安装到 ~/Applications
        return appURL
    }

    private static func sanitizeAppName(_ raw: String) -> String {
        let forbidden = CharacterSet(charactersIn: "/:\\?*\"<>|")
        let cleaned = raw.components(separatedBy: forbidden).joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.isEmpty { return "WebApp" }
        return String(cleaned.prefix(36))
    }

    private static func xmlEscape(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }

    private static func generateMinimalIcon(letter: String, outICNS: URL, tempRoot: URL) throws {
        let size: CGFloat = 1024
        let inner: CGFloat = 824
        let margin: CGFloat = 100
        let image = NSImage(size: NSSize(width: size, height: size))
        image.lockFocus()

        let rect = NSRect(x: margin, y: margin, width: inner, height: inner)
        let path = NSBezierPath(roundedRect: rect, xRadius: 185, yRadius: 185)
        NSColor(calibratedRed: 0.11, green: 0.12, blue: 0.14, alpha: 1.0).setFill()
        path.fill()

        NSColor(calibratedRed: 0.88, green: 0.31, blue: 0.24, alpha: 1.0).setFill()
        NSBezierPath(ovalIn: NSRect(x: margin + 120, y: margin + inner - 170, width: 44, height: 44)).fill()

        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 420, weight: .semibold),
            .foregroundColor: NSColor.white
        ]
        let str = NSAttributedString(string: letter, attributes: attrs)
        let sSize = str.size()
        str.draw(at: NSPoint(x: (size - sSize.width) / 2, y: (size - sSize.height) / 2 - 10))
        image.unlockFocus()

        guard let tiff = image.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff),
              let png = rep.representation(using: .png, properties: [:]) else { return }

        let iconset = tempRoot.appendingPathComponent("AppIcon.iconset", isDirectory: true)
        let basePNG = tempRoot.appendingPathComponent("base_icon.png")
        try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
        try png.write(to: basePNG)

        for sz in [16, 32, 128, 256, 512] {
            runTool("/usr/bin/sips", ["-z", "\(sz)", "\(sz)", basePNG.path, "--out", iconset.appendingPathComponent("icon_\(sz)x\(sz).png").path])
            let d = sz * 2
            runTool("/usr/bin/sips", ["-z", "\(d)", "\(d)", basePNG.path, "--out", iconset.appendingPathComponent("icon_\(sz)x\(sz)@2x.png").path])
        }
        runTool("/usr/bin/iconutil", ["-c", "icns", iconset.path, "-o", outICNS.path])
        try? FileManager.default.removeItem(at: iconset)
        try? FileManager.default.removeItem(at: basePNG)
    }

    @discardableResult
    private static func runTool(_ path: String, _ args: [String]) -> Int32 {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        p.standardOutput = Pipe()
        p.standardError = Pipe()
        try? p.run()
        p.waitUntilExit()
        return p.terminationStatus
    }
}
