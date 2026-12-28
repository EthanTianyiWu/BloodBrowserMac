import Foundation
import Security

/// 基于 macOS 系统钥匙串 (Keychain) 的加密密码本：
/// - 密码本体仅存储在系统加密钥匙串中（`kSecAttrAccessibleWhenUnlockedThisDeviceOnly`），绝不写入明文 JSON
/// - 本地 JSON 仅保存域名与用户名索引
@MainActor
final class PasswordVaultService: ObservableObject {
    @Published var credentials: [SavedCredential] = []

    private let serviceName = "com.local.bloodbrowser.gui.vault"
    private let indexURL: URL

    init() {
        indexURL = StorageService.shared.appSupportURL.appendingPathComponent("vault_index.json")
        credentials = loadIndex()
    }

    func saveCredential(domain: String, username: String, password: String) throws {
        let cleanDomain = domain.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let cleanUser = username.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanDomain.isEmpty, !cleanUser.isEmpty, !password.isEmpty else {
            throw NSError(domain: "PasswordVault", code: 1, userInfo: [NSLocalizedDescriptionKey: "域名、用户名与密码不能为空"])
        }

        let accountKey = "\(cleanDomain)::\(cleanUser)"
        let passwordData = Data(password.utf8)

        // 先删除同键旧条目再写入（原子更新）
        let deleteQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: serviceName,
            kSecAttrAccount as String: accountKey
        ]
        SecItemDelete(deleteQuery as CFDictionary)

        let addQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: serviceName,
            kSecAttrAccount as String: accountKey,
            kSecAttrLabel as String: "BloodBrowser (\(cleanDomain))",
            kSecValueData as String: passwordData,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        ]

        let status = SecItemAdd(addQuery as CFDictionary, nil)
        guard status == errSecSuccess else {
            throw NSError(domain: "PasswordVault", code: Int(status), userInfo: [NSLocalizedDescriptionKey: "钥匙串加密保存失败（状态码 \(status)）"])
        }

        if let idx = credentials.firstIndex(where: { $0.domain == cleanDomain && $0.username == cleanUser }) {
            credentials[idx].updatedAt = Date()
        } else {
            credentials.insert(SavedCredential(domain: cleanDomain, username: cleanUser), at: 0)
        }
        saveIndex(credentials)
    }

    func readPassword(for item: SavedCredential) -> String? {
        let accountKey = "\(item.domain)::\(item.username)"
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: serviceName,
            kSecAttrAccount as String: accountKey,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]

        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    func deleteCredential(_ item: SavedCredential) {
        let accountKey = "\(item.domain)::\(item.username)"
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: serviceName,
            kSecAttrAccount as String: accountKey
        ]
        SecItemDelete(query as CFDictionary)
        credentials.removeAll { $0.id == item.id }
        saveIndex(credentials)
    }

    private func loadIndex() -> [SavedCredential] {
        guard let data = try? Data(contentsOf: indexURL),
              let decoded = try? JSONDecoder().decode([SavedCredential].self, from: data) else {
            return []
        }
        return decoded
    }

    private func saveIndex(_ items: [SavedCredential]) {
        if let data = try? JSONEncoder().encode(items) {
            try? data.write(to: indexURL, options: [.atomic])
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: indexURL.path)
        }
    }

    func bestCredential(for host: String) -> (item: SavedCredential, password: String)? {
        let clean = host.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !clean.isEmpty else { return nil }
        let matched = credentials
            .filter { clean == $0.domain || clean.hasSuffix("." + $0.domain) }
            .sorted { $0.updatedAt > $1.updatedAt }
        guard let first = matched.first, let pwd = readPassword(for: first) else { return nil }
        return (first, pwd)
    }
}
