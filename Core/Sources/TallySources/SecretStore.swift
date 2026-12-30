import Foundation
import Security

/// Passwords and access links live in the Keychain, never in the library file.
///
/// On a Mac this is the login keychain, which only lets the app that saved an
/// item read it. The newer data protection keychain needs a provisioning
/// profile, which builds from source don't have.
public struct SecretStore: Sendable {
    public struct Failure: LocalizedError {
        let status: OSStatus
        public var errorDescription: String? { "Tally couldn’t use the Keychain (\(status))." }
    }

    private let service: String

    public init(service: String) {
        self.service = service
    }

    private func query(_ key: String) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: key]
    }

    public func save(_ secret: String, for key: String) throws {
        let value = [kSecValueData: Data(secret.utf8)] as [CFString: Any]
        var status = SecItemUpdate(query(key) as CFDictionary, value as CFDictionary)
        if status == errSecItemNotFound {
            let item = query(key).merging(value) { $1 }.merging([kSecAttrAccessible: kSecAttrAccessibleWhenUnlockedThisDeviceOnly]) { $1 }
            status = SecItemAdd(item as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw Failure(status: status) }
    }

    public func secret(for key: String) throws -> String? {
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query(key).merging([kSecReturnData: true, kSecMatchLimit: kSecMatchLimitOne]) { $1 } as CFDictionary, &item)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = item as? Data else { throw Failure(status: status) }
        return String(decoding: data, as: UTF8.self)
    }

    /// Everything saved here by name, also for sources nobody remembers.
    public func names() throws -> [String] {
        var items: CFTypeRef?
        let all = [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecReturnAttributes: true, kSecMatchLimit: kSecMatchLimitAll] as [CFString: Any]
        let status = SecItemCopyMatching(all as CFDictionary, &items)
        if status == errSecItemNotFound { return [] }
        guard status == errSecSuccess, let found = items as? [[CFString: Any]] else { throw Failure(status: status) }
        return found.compactMap { $0[kSecAttrAccount] as? String }
    }

    public func remove(_ key: String) throws {
        let status = SecItemDelete(query(key) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw Failure(status: status) }
    }

    /// Removes everything saved here, even for sources nobody remembers.
    public func removeAll() throws {
        let all = [kSecClass: kSecClassGenericPassword, kSecAttrService: service] as [CFString: Any]
        // A Mac keychain deletes one match at a time.
        for _ in 0..<1000 {
            let status = SecItemDelete(all as CFDictionary)
            if status == errSecItemNotFound { return }
            guard status == errSecSuccess else { throw Failure(status: status) }
        }
    }
}
