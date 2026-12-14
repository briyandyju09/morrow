import Foundation
import Security
import MorrowKit

/// Your keys, in the iPhone Keychain. If a fake-signed build can't reach the Keychain, they fall back to a file
/// in the app's private storage with full data protection (unreadable while the phone is locked).
final class KeychainSecrets: SecretStore {
    private let service = "app.morrow.ios"
    private var cache: [SecretKey: String] = [:]
    private let lock = NSLock()
    private let fallbackURL: URL

    init(folder: URL) {
        fallbackURL = folder.appendingPathComponent("keys.json")
        for k in SecretKey.allCases {
            if let v = read(k) { cache[k] = v }
        }
        if let data = try? Data(contentsOf: fallbackURL),
           let file = try? JSONDecoder().decode([String: String].self, from: data) {
            for (k, v) in file { if let key = SecretKey(rawValue: k), cache[key] == nil { cache[key] = v } }
        }
    }

    func get(_ key: SecretKey) -> String? {
        lock.lock(); defer { lock.unlock() }
        return cache[key].flatMap { $0.isEmpty ? nil : $0 }
    }

    func set(_ key: SecretKey, _ value: String) {
        let v = value.trimmingCharacters(in: .whitespacesAndNewlines)
        lock.lock(); cache[key] = v.isEmpty ? nil : v; lock.unlock()
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                kSecAttrAccount as String: key.rawValue]
        SecItemDelete(q as CFDictionary)
        var ok = v.isEmpty
        if !v.isEmpty {
            var add = q
            add[kSecValueData as String] = Data(v.utf8)
            add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            ok = SecItemAdd(add as CFDictionary, nil) == errSecSuccess
        }
        writeFallback(onlyIf: !ok, key: key)
    }

    private func read(_ key: SecretKey) -> String? {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                kSecAttrAccount as String: key.rawValue, kSecReturnData as String: true,
                                kSecMatchLimit as String: kSecMatchLimitOne]
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }

    /// Keychain refused (missing entitlement on a fake-signed build): keep keys in a protected file instead.
    private func writeFallback(onlyIf needed: Bool, key: SecretKey) {
        var file = (try? JSONDecoder().decode([String: String].self, from: Data(contentsOf: fallbackURL))) ?? [:]
        if needed, let v = get(key) { file[key.rawValue] = v } else { file.removeValue(forKey: key.rawValue) }
        if file.isEmpty { try? FileManager.default.removeItem(at: fallbackURL); return }
        if let data = try? JSONEncoder().encode(file) {
            try? data.write(to: fallbackURL, options: [.atomic, .completeFileProtection])
        }
    }
}
