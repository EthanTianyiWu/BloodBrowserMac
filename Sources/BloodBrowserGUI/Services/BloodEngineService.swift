import Foundation

/// 管理本地 `blood-browser` 后端进程，并提供 HTTP / CLI 调用封装
@MainActor
final class BloodEngineService: ObservableObject {
    @Published var isRunning: Bool = false
    @Published var installedVersion: String = "未安装"
    @Published var serverPort: Int = 9222
    @Published var lastLog: String = ""

    private var daemonProcess: Process?
    private let storage = StorageService.shared

    var baseURL: String {
        "http://127.0.0.1:\(serverPort)"
    }

    var usingBundledBinary: Bool {
        guard let bundled = Bundle.main.resourceURL?.appendingPathComponent("bin/blood-browser").path else {
            return false
        }
        return FileManager.default.isExecutableFile(atPath: bundled)
    }

    private func isolatedSandboxURL() -> URL {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = base.appendingPathComponent("Hydrogen/blood-sandbox", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func isolatedEnvironment(sandbox: URL) -> [String: String] {
        // 最小化隔离环境：不继承用户敏感环境变量，HOME 与 TMPDIR 均隔离至沙盒目录，不接触钥匙串与主浏览器 Cookie
        return [
            "HOME": sandbox.path,
            "TMPDIR": sandbox.path,
            "PATH": "/usr/bin:/bin",
            "LANG": "en_US.UTF-8"
        ]
    }

    func resolvedBinaryPath() -> String? {
        let fm = FileManager.default
        // 优先使用随 App 打包内置的最新 blood-browser 内核
        if let bundled = Bundle.main.resourceURL?.appendingPathComponent("bin/blood-browser").path,
           fm.isExecutableFile(atPath: bundled) {
            return bundled
        }

        let appManaged = storage.localBloodBinaryURL.path
        if fm.isExecutableFile(atPath: appManaged) {
            return appManaged
        }

        // 兜底检查常见 PATH 安装位置
        let candidates = [
            "/usr/local/bin/blood-browser",
            "/opt/homebrew/bin/blood-browser",
            "\(NSHomeDirectory())/.local/bin/blood-browser"
        ]
        return candidates.first { fm.isExecutableFile(atPath: $0) }
    }

    func refreshVersion() async {
        guard let binPath = resolvedBinaryPath() else {
            installedVersion = "未安装（请在设置中一键下载）"
            return
        }
        let output = await runCommand(executable: binPath, arguments: ["--version"])
        let cleaned = output.trimmingCharacters(in: .whitespacesAndNewlines)
        installedVersion = cleaned.isEmpty ? "已安装" : cleaned
    }

    func startDaemonIfNeeded() {
        if isRunning { return }
        guard let binPath = resolvedBinaryPath() else {
            lastLog = "未找到 blood-browser 可执行文件。请前往设置检查并下载最新版本。"
            return
        }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: binPath)
        // 启动本地 HTTP/CDP 服务（若 upstream CLI 参数变化，自动回退为 CLI 单次调用）
        process.arguments = ["serve", "--port", "\(serverPort)"]
        let sandbox = isolatedSandboxURL()
        process.currentDirectoryURL = sandbox
        process.environment = isolatedEnvironment(sandbox: sandbox)

        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        pipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            if let str = String(data: data, encoding: .utf8), !str.isEmpty {
                Task { @MainActor in
                    self?.lastLog = String(str.suffix(500))
                }
            }
        }

        process.terminationHandler = { [weak self] _ in
            Task { @MainActor in
                self?.isRunning = false
                self?.daemonProcess = nil
            }
        }

        do {
            try process.run()
            daemonProcess = process
            isRunning = true
            lastLog = "blood-browser 后端已在 \(baseURL) 启动"
        } catch {
            lastLog = "启动失败：\(error.localizedDescription)"
            isRunning = false
        }
    }

    func stopDaemon() {
        daemonProcess?.terminate()
        daemonProcess = nil
        isRunning = false
    }

    func restartDaemon() {
        stopDaemon()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            self.startDaemonIfNeeded()
        }
    }

    /// 获取经过 JS 执行后的完整 HTML
    func fetchHTML(url: String) async throws -> String {
        // 1. 优先走本地 HTTP 服务 (/v1/html)
        if let endpoint = URL(string: "\(baseURL)/v1/html") {
            var request = URLRequest(url: endpoint)
            request.httpMethod = "POST"
            request.timeoutInterval = 20
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: ["url": url])

            if let (data, response) = try? await URLSession.shared.data(for: request),
               let http = response as? HTTPURLResponse,
               (200...299).contains(http.statusCode),
               let html = String(data: data, encoding: .utf8),
               !html.isEmpty {
                return html
            }
        }

        // 2. 回退到 CLI 模式: blood-browser html <url>
        guard let binPath = resolvedBinaryPath() else {
            throw NSError(
                domain: "BloodEngine",
                code: 404,
                userInfo: [NSLocalizedDescriptionKey: "未安装 blood-browser 后端。可在右上角切换为「WebKit 原生」模式继续浏览，或在设置中点击「立即检查并下载后端」。"]
            )
        }
        let html = await runCommand(executable: binPath, arguments: ["html", url])
        if html.isEmpty {
            throw NSError(
                domain: "BloodEngine",
                code: 500,
                userInfo: [NSLocalizedDescriptionKey: "blood-browser 未返回页面内容，请检查网络或尝试切换至 WebKit 模式。"]
            )
        }
        return html
    }

    /// 调用 CLI 截取页面快照（可用于快速预览或导出）
    func fetchScreenshot(url: String) async -> Data? {
        guard let binPath = resolvedBinaryPath() else { return nil }
        let tempFile = FileManager.default.temporaryDirectory
            .appendingPathComponent("blood-shot-\(UUID().uuidString).png")
        _ = await runCommand(executable: binPath, arguments: ["screenshot", url, "-o", tempFile.path])
        let data = try? Data(contentsOf: tempFile)
        try? FileManager.default.removeItem(at: tempFile)
        return data
    }

    private func runCommand(executable: String, arguments: [String]) async -> String {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let sandbox = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?.appendingPathComponent("Hydrogen/blood-sandbox", isDirectory: true)
                    ?? FileManager.default.temporaryDirectory
                try? FileManager.default.createDirectory(at: sandbox, withIntermediateDirectories: true)
                let proc = Process()
                proc.executableURL = URL(fileURLWithPath: executable)
                proc.arguments = arguments
                proc.currentDirectoryURL = sandbox
                proc.environment = [
                    "HOME": sandbox.path,
                    "TMPDIR": sandbox.path,
                    "PATH": "/usr/bin:/bin",
                    "LANG": "en_US.UTF-8"
                ]
                let pipe = Pipe()
                proc.standardOutput = pipe
                proc.standardError = Pipe()
                do {
                    try proc.run()
                    proc.waitUntilExit()
                    let data = pipe.fileHandleForReading.readDataToEndOfFile()
                    continuation.resume(returning: String(data: data, encoding: .utf8) ?? "")
                } catch {
                    continuation.resume(returning: "")
                }
            }
        }
    }
}
