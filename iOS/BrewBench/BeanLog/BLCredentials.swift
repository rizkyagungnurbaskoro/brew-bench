import Foundation
import Security

/// BeanLog session credentials of one workspace. Secrets: stored only in the Keychain.
struct BLTokens: Codable, Equatable {
    var accessToken: String
    var refreshToken: String
    var accessExpiresAt: Date
    var refreshExpiresAt: Date
    var sessionID: String
    /// The origin these tokens belong to; they are never sent anywhere else.
    var server: String
}

extension BLTokens: CustomStringConvertible, CustomDebugStringConvertible {
    /// Never print a token, even in a debugger log.
    var description: String { "BLTokens(session: \(sessionID), server: \(server), access ≤ \(accessExpiresAt))" }
    var debugDescription: String { description }
}

/// Keychain storage for BeanLog tokens, one item per workspace key, readable only on this
/// device after first unlock (`kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`, as BeanLog's
/// mobile contract specifies). Nothing is written to UserDefaults or logs.
protocol BLCredentialStoring {
    func load(_ key: WorkspaceKey) -> BLTokens?
    func save(_ tokens: BLTokens, for key: WorkspaceKey) throws
    func delete(_ key: WorkspaceKey)
}

struct BLKeychainStore: BLCredentialStoring {
    /// Derived from the bundle id: the production app keeps `com.kiigung.brewbench.beanlog` (its
    /// existing items), and a development build (another bundle id) never shares a service.
    var service = (Bundle.main.bundleIdentifier ?? "com.kiigung.brewbench") + ".beanlog"

    /// A refused Keychain write. Shown to the person as our own wording, never as the system's
    /// "The operation couldn't be completed (… error 0.)". Only a Keychain that is locked right now says "unlock the
    /// phone"; every other status (for example -34018, missing entitlements, or -25293, authentication failed) gets the
    /// generic wording, because unlocking would not help.
    enum KeychainError: Error, LocalizedError {
        case status(OSStatus)
        var errorDescription: String? {
            if case .status(let code) = self, code == errSecInteractionNotAllowed { return L10n.BeanLog.keychainLocked }
            return L10n.BeanLog.keychainFailed
        }
    }

    private func query(_ key: WorkspaceKey) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: key.directoryName]
    }

    func load(_ key: WorkspaceKey) -> BLTokens? {
        var q = query(key)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let data = out as? Data,
              let tokens = try? JSONDecoder().decode(BLTokens.self, from: data), tokens.server == key.server else { return nil }
        return tokens
    }

    func save(_ tokens: BLTokens, for key: WorkspaceKey) throws {
        let data = try JSONEncoder().encode(tokens)
        let attrs: [String: Any] = [kSecValueData as String: data,
                                    kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        let status = SecItemUpdate(query(key) as CFDictionary, attrs as CFDictionary)
        if status == errSecItemNotFound {
            var item = query(key)
            item.merge(attrs) { $1 }
            let added = SecItemAdd(item as CFDictionary, nil)
            guard added == errSecSuccess else { throw KeychainError.status(added) }
        } else if status != errSecSuccess {
            throw KeychainError.status(status)
        }
    }

    func delete(_ key: WorkspaceKey) {
        SecItemDelete(query(key) as CFDictionary)
    }
}

/// In-memory credentials for tests.
final class BLMemoryCredentialStore: BLCredentialStoring {
    private var items: [WorkspaceKey: BLTokens] = [:]
    private let lock = NSLock()
    func load(_ key: WorkspaceKey) -> BLTokens? { lock.lock(); defer { lock.unlock() }; return items[key] }
    func save(_ tokens: BLTokens, for key: WorkspaceKey) throws { lock.lock(); items[key] = tokens; lock.unlock() }
    func delete(_ key: WorkspaceKey) { lock.lock(); items[key] = nil; lock.unlock() }
}
