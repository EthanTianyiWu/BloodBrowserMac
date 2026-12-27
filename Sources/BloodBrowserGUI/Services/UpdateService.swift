import Foundation

/// 定时检查 `context-dot-dev/blood-browser` GitHub 仓库最新 Release 并热更新本地后端
@MainActor
final class UpdateService: ObservableObject {
    @Published var frequency: UpdateFrequency {
        didSet {
            UserDefaults.standard.set(frequency.rawValue, forKey: Self.freqKey)
            rescheduleTimer()
        }
    }
    @Published var autoInstall: Bool {
        didSet {
            UserDefaults.standard.set(autoInstall, forKey: Self.autoInstallKey)
        }
    }
    @Published var lastCheckDate: Date? {
        didSet {
            if let d = lastCheckDate {
                UserDefaults.standard.set(d.timeIntervalSince1970, forKey: Self.lastCheckKey)
            }
        }
    }
    @Published var latestVersion: String = "-"
    @Published var statusMessage: String = "尚未检查更新"
    @Published var isChecking: Bool = false
    @Published var isDownloading: Bool = false
    @Published var availableRelease: GitHubReleaseInfo?

    private var timer: Timer?
    private let storage = StorageService.shared
    private let repoAPI = "https://api.github.com/repos/context-dot-dev/blood-browser/releases/latest"

    private static let freqKey = "update.frequency"
    private static let autoInstallKey = "update.autoInstall"
    private static let lastCheckKey = "update.lastCheck"

    init() {
        let savedFreq = UserDefaults.standard.string(forKey: Self.freqKey) ?? UpdateFrequency.daily.rawValue
        self.frequency = UpdateFrequency(rawValue: savedFreq) ?? .daily
        self.autoInstall = UserDefaults.standard.object(forKey: Self.autoInstallKey) as? Bool ?? false
        let ts = UserDefaults.standard.double(forKey: Self.lastCheckKey)
        self.lastCheckDate = ts > 0 ? Date(timeIntervalSince1970: ts) : nil
        rescheduleTimer()
    }

    func performStartupCheckIfDue(engine: BloodEngineService) {
        guard let interval = frequency.intervalSeconds else { return }
        if let last = lastCheckDate, Date().timeIntervalSince(last) < interval {
            return
        }
        Task {
            await checkForUpdates(engine: engine, allowAutoInstall: autoInstall)
        }
    }

    func rescheduleTimer() {
        timer?.invalidate()
        timer = nil
        guard let interval = frequency.intervalSeconds else { return }
        timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            guard let self else { return }
            Task { @MainActor in
                self.statusMessage = "已触发定时更新检查…"
            }
        }
    }

    func checkForUpdates(engine: BloodEngineService, allowAutoInstall: Bool = false) async {
        guard !isChecking else { return }
        isChecking = true
        defer { isChecking = false }

        statusMessage = "正在连接 GitHub 检查 context-dot-dev/blood-browser…"
        guard let url = URL(string: repoAPI) else { return }

        var request = URLRequest(url: url)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 15

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
                statusMessage = "检查失败：GitHub API 返回异常状态码"
                return
            }

            let release = try JSONDecoder().decode(GitHubReleaseInfo.self, from: data)
            availableRelease = release
            latestVersion = release.tagName
            lastCheckDate = Date()

            let current = engine.installedVersion
            if current.contains(release.tagName) {
                statusMessage = "当前已是最新版本（\(release.tagName)）"
            } else {
                statusMessage = "发现新版本：\(release.tagName)（当前：\(current)）"
                if allowAutoInstall {
                    await installRelease(release, engine: engine)
                }
            }
        } catch {
            statusMessage = "检查更新失败：\(error.localizedDescription)"
        }
    }

    func installRelease(_ release: GitHubReleaseInfo, engine: BloodEngineService) async {
        guard !isDownloading else { return }
        isDownloading = true
        defer { isDownloading = false }

        // 优先匹配 Apple Silicon (darwin/macOS + arm64/aarch64) 资产
        let asset = release.assets.first { item in
            let n = item.name.lowercased()
            let isMac = n.contains("darwin") || n.contains("mac")
            let isArm = n.contains("arm64") || n.contains("aarch64")
            return isMac && isArm
        }

        guard let targetAsset = asset,
              let downloadURL = URL(string: targetAsset.browserDownloadURL) else {
            statusMessage = "未在 \(release.tagName) 中找到 macOS Apple Silicon (arm64) 预编译文件，请点击打开 Release 页面手动查看。"
            return
        }

        statusMessage = "正在下载 \(targetAsset.name)…"
        do {
            let (tempURL, response) = try await URLSession.shared.download(from: downloadURL)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                statusMessage = "下载失败：服务器返回异常"
                return
            }

            let fm = FileManager.default
            let dest = storage.localBloodBinaryURL
            engine.stopDaemon()

            let lower = targetAsset.name.lowercased()
            if lower.hasSuffix(".tar.gz") || lower.hasSuffix(".tgz") {
                try extractTarGzAndInstall(archiveURL: tempURL, destinationBinary: dest)
            } else if lower.hasSuffix(".zip") {
                try extractZipAndInstall(archiveURL: tempURL, destinationBinary: dest)
            } else {
                if fm.fileExists(atPath: dest.path) {
                    try fm.removeItem(at: dest)
                }
                try fm.moveItem(at: tempURL, to: dest)
            }

            // 赋予执行权限并移除 macOS quarantine 属性
            try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: dest.path)
            removeQuarantine(path: dest.path)

            await engine.refreshVersion()
            engine.restartDaemon()
            statusMessage = "已成功集成更新：\(release.tagName)"
        } catch {
            statusMessage = "安装更新失败：\(error.localizedDescription)"
        }
    }

    private func extractTarGzAndInstall(archiveURL: URL, destinationBinary: URL) throws {
        let staging = FileManager.default.temporaryDirectory.appendingPathComponent("blood-extract-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: staging) }

        let tar = Process()
        tar.executableURL = URL(fileURLWithPath: "/usr/bin/tar")
        tar.arguments = ["-xzf", archiveURL.path, "-C", staging.path]
        try tar.run()
        tar.waitUntilExit()

        guard let found = findBinary(in: staging) else {
            throw NSError(domain: "UpdateService", code: 2, userInfo: [NSLocalizedDescriptionKey: "压缩包中未找到 blood-browser 可执行文件"])
        }
        try replaceFile(from: found, to: destinationBinary)
    }

    private func extractZipAndInstall(archiveURL: URL, destinationBinary: URL) throws {
        let staging = FileManager.default.temporaryDirectory.appendingPathComponent("blood-extract-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: staging) }

        let unzip = Process()
        unzip.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        unzip.arguments = ["-o", archiveURL.path, "-d", staging.path]
        try unzip.run()
        unzip.waitUntilExit()

        guard let found = findBinary(in: staging) else {
            throw NSError(domain: "UpdateService", code: 3, userInfo: [NSLocalizedDescriptionKey: "ZIP 中未找到 blood-browser 可执行文件"])
        }
        try replaceFile(from: found, to: destinationBinary)
    }

    private func findBinary(in directory: URL) -> URL? {
        let fm = FileManager.default
        if let enumerator = fm.enumerator(at: directory, includingPropertiesForKeys: nil) {
            for case let fileURL as URL in enumerator {
                if fileURL.lastPathComponent == "blood-browser" {
                    return fileURL
                }
            }
        }
        return nil
    }

    private func replaceFile(from source: URL, to destination: URL) throws {
        let fm = FileManager.default
        if fm.fileExists(atPath: destination.path) {
            try fm.removeItem(at: destination)
        }
        try fm.copyItem(at: source, to: destination)
    }

    private func removeQuarantine(path: String) {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/xattr")
        proc.arguments = ["-d", "com.apple.quarantine", path]
        try? proc.run()
        proc.waitUntilExit()
    }
}
