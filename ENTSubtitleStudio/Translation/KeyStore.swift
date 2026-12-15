// Khóa API: tên và trạng thái lưu trong cài đặt; phần bí mật lưu trong Keychain của iPad
// (thay cho Windows Credential Manager). Không bao giờ ghi khóa vào nhật ký hay tệp dự án.
import Foundation
import Security

struct APIKeyEntry: Codable, Identifiable, Hashable {
    var id = UUID().uuidString
    var provider: ProviderKind
    var label: String
    var enabled = true
    var hint = ""          // 4 ký tự cuối để nhận ra khóa
}

final class KeyStore: ObservableObject {
    static let shared = KeyStore()
    private static let service = "vn.ent.subtitlestudio.apikeys"
    private static let defaultsKey = "apiKeys.v1"

    @Published private(set) var entries: [APIKeyEntry] = []

    init() {
        if let data = UserDefaults.standard.data(forKey: KeyStore.defaultsKey),
           let list = try? JSONDecoder().decode([APIKeyEntry].self, from: data) {
            entries = list
        }
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(entries) {
            UserDefaults.standard.set(data, forKey: KeyStore.defaultsKey)
        }
    }

    func keys(for provider: ProviderKind) -> [APIKeyEntry] { entries.filter { $0.provider == provider } }

    func add(provider: ProviderKind, label: String, secret: String) {
        let clean = secret.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        var e = APIKeyEntry(provider: provider, label: label.isEmpty ? "Khóa \(keys(for: provider).count + 1)" : label)
        e.hint = String(clean.suffix(4))
        KeyStore.write(account: e.id, secret: clean)
        entries.append(e)
        persist()
    }

    func remove(_ entry: APIKeyEntry) {
        KeyStore.delete(account: entry.id)
        entries.removeAll { $0.id == entry.id }
        persist()
    }

    func setEnabled(_ entry: APIKeyEntry, _ on: Bool) {
        guard let i = entries.firstIndex(where: { $0.id == entry.id }) else { return }
        entries[i].enabled = on
        persist()
    }

    func secret(for entry: APIKeyEntry) -> String? { KeyStore.read(account: entry.id) }

    // MARK: Keychain

    private static func base(_ account: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account]
    }

    private static func write(account: String, secret: String) {
        delete(account: account)
        var q = base(account)
        q[kSecValueData as String] = Data(secret.utf8)
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(q as CFDictionary, nil)
    }

    private static func read(account: String) -> String? {
        var q = base(account)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private static func delete(account: String) {
        SecItemDelete(base(account) as CFDictionary)
    }
}
