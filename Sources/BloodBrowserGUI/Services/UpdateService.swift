import Foundation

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
    @Published var installedReleaseTag: String {
        didSet {
            UserDefaults.standard.set(installedReleaseTag, forKey: Self.installedTagKey)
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
    private static let installedTagKey = "update.installedTag"

    init() {
        let savedFreq = UserDefaults.standard.string(forKey: Self.freqKey) ?? UpdateFrequency.daily.rawValue
        self.frequency = UpdateFrequency(rawValue: savedFreq) ?? .daily
        self.autoInstall = UserDefaults.standard.object(forKey: Self.autoInstallKey) as? Bool ?? false
        self.installedReleaseTag = UserDefaults.standard.string(forKey: Self.installedTagKey) ?? ""
        let ts = UserDefaults.standard.double(forKey: Self.lastCheckKey)
        self.lastCheckDate = ts > 0 ? Date(timeIntervalSince1970: ts) : nil
        rescheduleTimer()
    }

    func performStartupCheckIfDue(engine: BloodEngineService) {
        guard let interval = frequency.intervalSeconds else { return }
        if let last = lastCheckDate, Date().timeIntervalSince(last) < interval { return }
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

            let current = installedReleaseTag.isEmpty ? engine.installedVersion : installedReleaseTag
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

        let asset = release.assets.first { item in
            let n = item.name.lowercased()
            let isMac = n.contains("darwin") || n.contains("mac")
            let isArm = n.contains("arm64") || n.contains("aarch64")
            return isMac && isArm
        }

        guard let targetAsset = asset,
              let downloadURL = URL(string: targetAsset.browserDownloadURL) else {
            statusMessage = "未在 \(release.tagName) 中找到 macOS arm64 预编译文件。"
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
            let isGzipMagic = hasGzipMagicBytes(at: tempURL)

            if lower.hasSuffix(".tar.gz") || lower.hasSuffix(".tgz") {
                try extractTarGzAndInstall(archiveURL: tempURL, destinationBinary: dest)
            } else if lower.hasSuffix(".zip") {
                try extractZipAndInstall(archiveURL: tempURL, destinationBinary: dest)
            } else if lower.hasSuffix(".gz") || isGzipMagic {
                try extractSingleGzipAndInstall(archiveURL: tempURL, destinationBinary: dest)
            } else {
                if fm.fileExists(atPath: dest.path) { try fm.removeItem(at: dest) }
                try fm.moveItem(at: tempURL, to: dest)
            }

            // 二次保险：如果解压后仍以 gzip 魔数开头则报错避免覆盖坏文件
            if hasGzipMagicBytes(at: dest) {
                throw NSError(domain: "UpdateService", code: 4, userInfo: [NSLocalizedDescriptionKey: "下载文件仍为压缩态，解压失败。"])
            }

            try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: dest.path)
            removeQuarantine(path: dest.path)

            installedReleaseTag = release.tagName
            await engine.refreshVersion()
            if engine.installedVersion == "已安装" || engine.installedVersion.isEmpty {
                engine.installedVersion = release.tagName
            }
            engine.restartDaemon()
            statusMessage = "已成功集成更新：\(release.tagName)"
        } catch {
            statusMessage = "安装更新失败：\(error.localizedDescription)"
        }
    }

    private func hasGzipMagicBytes(at url: URL) -> Bool {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? handle.close() }
        let bytes = try? handle.read(upToCount: 2)
        guard let b = bytes, b.count == 2 else { return false }
        return b[0] == 0x1f && b[1] == 0x8b
    }

    private func extractSingleGzipAndInstall(archiveURL: URL, destinationBinary: URL) throws {
        let fm = FileManager.default
        let staging = fm.temporaryDirectory.appendingPathComponent("blood-gz-\(UUID().uuidString)")
        try fm.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: staging) }

        let gzPath = staging.appendingPathComponent("blood-browser.gz")
        try fm.copyItem(at: archiveURL, to: gzPath)

        let gunzip = Process()
        gunzip.executableURL = URL(fileURLWithPath: "/usr/bin/gunzip")
        gunzip.arguments = ["-f", gzPath.path]
        try gunzip.run()
        gunzip.waitUntilExit()

        let outFile = staging.appendingPathComponent("blood-browser")
        guard gunzip.terminationStatus == 0, fm.fileExists(atPath: outFile.path) else {
            throw NSError(domain: "UpdateService", code: 5, userInfo: [NSLocalizedDescriptionKey: "gunzip 解压失败"])
        }
        try replaceFile(from: outFile, to: destinationBinary)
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
                if fileURL.lastPathComponent == "blood-browser" { return fileURL }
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
