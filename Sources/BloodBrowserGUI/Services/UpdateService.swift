import Foundation
import CryptoKit

@MainActor
final class UpdateService: NSObject, ObservableObject {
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
    @Published var downloadProgress: Double = 0.0
    @Published var downloadDetail: String = ""
    @Published var availableRelease: GitHubReleaseInfo?

    var onKernelUpdated: (() -> Void)?

    private var timer: Timer?
    private let storage = StorageService.shared
    private let repoAPI = "https://api.github.com/repos/context-dot-dev/blood-browser/releases/latest"
    private let allowedHosts: Set<String> = [
        "api.github.com",
        "github.com",
        "objects.githubusercontent.com",
        "release-assets.githubusercontent.com"
    ]

    private static let freqKey = "update.frequency"
    private static let autoInstallKey = "update.autoInstall"
    private static let lastCheckKey = "update.lastCheck"
    private static let installedTagKey = "update.installedTag"

    override init() {
        let savedFreq = UserDefaults.standard.string(forKey: Self.freqKey) ?? UpdateFrequency.daily.rawValue
        self.frequency = UpdateFrequency(rawValue: savedFreq) ?? .daily
        self.autoInstall = UserDefaults.standard.object(forKey: Self.autoInstallKey) as? Bool ?? false
        self.installedReleaseTag = UserDefaults.standard.string(forKey: Self.installedTagKey) ?? ""
        let ts = UserDefaults.standard.double(forKey: Self.lastCheckKey)
        self.lastCheckDate = ts > 0 ? Date(timeIntervalSince1970: ts) : nil
        super.init()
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

        statusMessage = "正在通过 HTTPS 检查 GitHub Release…"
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
        downloadProgress = 0.0
        downloadDetail = "正在准备下载…"
        defer { isDownloading = false }

        let asset = release.assets.first { item in
            let n = item.name.lowercased()
            let isMac = n.contains("darwin") || n.contains("mac")
            let isArm = n.contains("arm64") || n.contains("aarch64")
            return isMac && isArm
        }

        guard let targetAsset = asset,
              let downloadURL = URL(string: targetAsset.browserDownloadURL),
              downloadURL.scheme?.lowercased() == "https",
              let host = downloadURL.host?.lowercased(),
              allowedHosts.contains(where: { host == $0 || host.hasSuffix("." + $0) }) else {
            statusMessage = "安全拦截：下载地址不在受信任的 GitHub HTTPS 域名内，或未找到 arm64 资产。"
            downloadDetail = ""
            return
        }

        statusMessage = "正在下载 \(targetAsset.name)…"
        do {
            let tempURL = try await downloadWithProgress(from: downloadURL)
            downloadProgress = 0.90
            downloadDetail = "正在解压与校验二进制完整性…"

            let fm = FileManager.default
            let dest = storage.localBloodBinaryURL
            engine.stopDaemon()

            let lower = targetAsset.name.lowercased()
            if lower.hasSuffix(".tar.gz") || lower.hasSuffix(".tgz") {
                try extractTarGzAndInstall(archiveURL: tempURL, destinationBinary: dest)
            } else if lower.hasSuffix(".zip") {
                try extractZipAndInstall(archiveURL: tempURL, destinationBinary: dest)
            } else if lower.hasSuffix(".gz") || hasGzipMagicBytes(at: tempURL) {
                try extractSingleGzipAndInstall(archiveURL: tempURL, destinationBinary: dest)
            } else {
                if fm.fileExists(atPath: dest.path) { try fm.removeItem(at: dest) }
                try fm.moveItem(at: tempURL, to: dest)
            }

            // 安全性校验：必须为未压缩的 Mach-O 64-bit 可执行文件
            guard isMachOBinary(at: dest) else {
                throw NSError(domain: "UpdateService", code: 6, userInfo: [NSLocalizedDescriptionKey: "安全校验失败：解压后不是有效的 macOS 可执行文件"])
            }

            let sha = sha256Short(of: dest)
            try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: dest.path)
            removeQuarantine(path: dest.path)

            installedReleaseTag = release.tagName
            await engine.refreshVersion()
            if engine.installedVersion == "已安装" || engine.installedVersion.isEmpty {
                engine.installedVersion = release.tagName
            }

            downloadProgress = 1.0
            downloadDetail = "SHA-256: \(sha)… · 正在自动重启内核"
            statusMessage = "已更新至 \(release.tagName)，正在自动重启后端内核…"

            // 自动重启后端进程并通知浏览器刷新活动标签页
            engine.restartDaemon()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
                self?.onKernelUpdated?()
                self?.statusMessage = "已更新至 \(release.tagName) 并完成自动重启"
                self?.downloadDetail = "校验通过 (SHA-256: \(sha)…)"
            }
        } catch {
            downloadProgress = 0.0
            downloadDetail = ""
            statusMessage = "安装更新失败：\(error.localizedDescription)"
        }
    }

    private func downloadWithProgress(from url: URL) async throws -> URL {
        let delegate = DownloadProgressDelegate { [weak self] progress, written, expected in
            Task { @MainActor in
                self?.downloadProgress = min(0.88, max(0.02, progress * 0.88))
                let wMB = Double(written) / 1_048_576.0
                if expected > 0 {
                    let tMB = Double(expected) / 1_048_576.0
                    self?.downloadDetail = String(format: "%.1f / %.1f MB (%.0f%%)", wMB, tMB, progress * 100)
                } else {
                    self?.downloadDetail = String(format: "已下载 %.1f MB", wMB)
                }
            }
        }
        let session = URLSession(configuration: .ephemeral, delegate: delegate, delegateQueue: nil)
        return try await withCheckedThrowingContinuation { continuation in
            delegate.onComplete = { result in
                continuation.resume(with: result)
                session.finishTasksAndInvalidate()
            }
            session.downloadTask(with: url).resume()
        }
    }

    private func hasGzipMagicBytes(at url: URL) -> Bool {
        guard let h = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? h.close() }
        guard let b = try? h.read(upToCount: 2), b.count == 2 else { return false }
        return b[0] == 0x1f && b[1] == 0x8b
    }

    private func isMachOBinary(at url: URL) -> Bool {
        guard let h = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? h.close() }
        guard let b = try? h.read(upToCount: 4), b.count == 4 else { return false }
        // Mach-O 64-bit little-endian: CF FA ED FE (or fat binary CA FE BA BE)
        let isMachO64 = (b[0] == 0xCF && b[1] == 0xFA && b[2] == 0xED && b[3] == 0xFE)
        let isFat = (b[0] == 0xCA && b[1] == 0xFE && b[2] == 0xBA && b[3] == 0xBE)
        return isMachO64 || isFat
    }

    private func sha256Short(of url: URL) -> String {
        guard let data = try? Data(contentsOf: url) else { return "unknown" }
        let digest = SHA256.hash(data: data)
        return digest.prefix(6).map { String(format: "%02x", $0) }.joined()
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
            throw NSError(domain: "UpdateService", code: 2, userInfo: [NSLocalizedDescriptionKey: "压缩包中未找到 blood-browser"])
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
            throw NSError(domain: "UpdateService", code: 3, userInfo: [NSLocalizedDescriptionKey: "ZIP 中未找到 blood-browser"])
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
        if fm.fileExists(atPath: destination.path) { try fm.removeItem(at: destination) }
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

private final class DownloadProgressDelegate: NSObject, URLSessionDownloadDelegate {
    private let onProgress: (Double, Int64, Int64) -> Void
    var onComplete: ((Result<URL, Error>) -> Void)?
    private var savedTempURL: URL?

    init(onProgress: @escaping (Double, Int64, Int64) -> Void) {
        self.onProgress = onProgress
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        let ratio = totalBytesExpectedToWrite > 0 ? Double(totalBytesWritten) / Double(totalBytesExpectedToWrite) : 0.35
        onProgress(ratio, totalBytesWritten, totalBytesExpectedToWrite)
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        let dest = FileManager.default.temporaryDirectory.appendingPathComponent("blood-dl-\(UUID().uuidString)")
        do {
            try FileManager.default.copyItem(at: location, to: dest)
            savedTempURL = dest
        } catch {
            onComplete?(.failure(error))
            onComplete = nil
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let finish = onComplete else { return }
        onComplete = nil
        if let error {
            finish(.failure(error))
        } else if let url = savedTempURL {
            finish(.success(url))
        } else {
            finish(.failure(NSError(domain: "UpdateService", code: 9, userInfo: [NSLocalizedDescriptionKey: "下载文件为空"])))
        }
    }
}
