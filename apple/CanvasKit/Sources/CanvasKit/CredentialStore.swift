import Foundation
import Security
import Synchronization

/// The Canvas address and personal access token.
public struct CanvasCredentials: Codable, Sendable, Equatable {
    public var baseURL: URL
    public var token: String

    public init(baseURL: URL, token: String) {
        self.baseURL = baseURL
        self.token = token
    }
}

/// Somewhere to keep the credentials between launches.
public protocol CredentialStore: Sendable {
    func load() throws(CanvasError) -> CanvasCredentials?
    func save(_ credentials: CanvasCredentials) throws(CanvasError)
    func clear() throws(CanvasError)
}

/// Keeps the credentials in the Keychain as one generic-password item. The item stays on this
/// device (no iCloud Keychain sync) and can be read after the first unlock, so background
/// refresh can use it later.
public struct KeychainCredentialStore: CredentialStore {
    public let service: String
    public let account: String

    public init(service: String = "CanvasCompanion", account: String = "canvas-credentials") {
        self.service = service
        self.account = account
    }

    private var baseQuery: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
    }

    public func load() throws(CanvasError) -> CanvasCredentials? {
        var query = baseQuery
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data else {
            throw CanvasError("The saved token couldn't be read from the Keychain (\(status)). Please enter it again.")
        }
        do {
            return try JSONDecoder().decode(CanvasCredentials.self, from: data)
        } catch {
            throw CanvasError("The saved token couldn't be unlocked. Please enter it again.")
        }
    }

    public func save(_ credentials: CanvasCredentials) throws(CanvasError) {
        let data: Data
        do {
            data = try JSONEncoder().encode(credentials)
        } catch {
            throw CanvasError("The token couldn't be prepared for saving.")
        }
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]
        var status = SecItemUpdate(baseQuery as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            let item = baseQuery.merging(attributes) { _, new in new }
            status = SecItemAdd(item as CFDictionary, nil)
        }
        guard status == errSecSuccess else {
            throw CanvasError("The token couldn't be saved to the Keychain (\(status)).")
        }
    }

    public func clear() throws(CanvasError) {
        let status = SecItemDelete(baseQuery as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw CanvasError("The saved token couldn't be removed from the Keychain (\(status)).")
        }
    }
}

/// Keeps the credentials in memory only: for tests, SwiftUI previews and dev overrides.
public final class InMemoryCredentialStore: CredentialStore {
    private let value: Mutex<CanvasCredentials?>

    public init(_ credentials: CanvasCredentials? = nil) {
        value = Mutex(credentials)
    }

    public func load() throws(CanvasError) -> CanvasCredentials? { value.withLock { $0 } }
    public func save(_ credentials: CanvasCredentials) throws(CanvasError) { value.withLock { $0 = credentials } }
    public func clear() throws(CanvasError) { value.withLock { $0 = nil } }
}
