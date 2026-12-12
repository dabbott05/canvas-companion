import Foundation
import Testing
@testable import CanvasKit

@Suite("Credential storage")
struct CredentialStoreTests {
    let sample = CanvasCredentials(baseURL: URL(string: "https://school.instructure.com")!, token: "abc123")

    @Test("In-memory store saves, loads and clears")
    func inMemory() throws {
        let store = InMemoryCredentialStore()
        #expect(try store.load() == nil)
        try store.save(sample)
        #expect(try store.load() == sample)
        try store.clear()
        #expect(try store.load() == nil)
    }

    @Test("Keychain store round-trips and replaces the saved token")
    func keychain() throws {
        // A throwaway service name, so this never touches the app's real item.
        let store = KeychainCredentialStore(service: "CanvasCompanionTests-\(UUID().uuidString)")
        defer { try? store.clear() }

        #expect(try store.load() == nil)
        try store.save(sample)
        #expect(try store.load() == sample)

        var updated = sample
        updated.token = "new-token"
        try store.save(updated)
        #expect(try store.load() == updated)

        try store.clear()
        #expect(try store.load() == nil)
        try store.clear() // clearing twice is fine
    }
}
