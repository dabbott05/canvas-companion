import CanvasKit
import Foundation
import Observation

/// What the app is showing, and the connect/disconnect actions behind it.
@MainActor
@Observable
final class AppModel {
    enum Phase: Equatable {
        case loading
        case setup(message: String?)
        case connected(userName: String, site: URL)
        case failed(message: String)
    }

    private(set) var phase: Phase = .loading
    /// The last Canvas address used, to prefill the connect form.
    private(set) var savedBaseURL: URL?

    private let store: any CredentialStore

    init(store: any CredentialStore = AppModel.defaultStore()) {
        self.store = store
    }

    /// In Debug builds you can point the app at the mock Canvas server with the
    /// CANVAS_DEV_BASE_URL and CANVAS_DEV_TOKEN environment variables (set them in the scheme).
    /// Release builds always use the Keychain.
    nonisolated static func defaultStore() -> any CredentialStore {
        #if DEBUG
        let env = ProcessInfo.processInfo.environment
        if let base = env["CANVAS_DEV_BASE_URL"], let token = env["CANVAS_DEV_TOKEN"],
           let url = try? normalizeBaseURL(base) {
            return InMemoryCredentialStore(CanvasCredentials(baseURL: url, token: token))
        }
        #endif
        return KeychainCredentialStore()
    }

    func start() async {
        phase = .loading
        let saved: CanvasCredentials?
        do {
            saved = try store.load()
        } catch {
            phase = .setup(message: error.message)
            return
        }
        guard let saved else {
            phase = .setup(message: nil)
            return
        }
        savedBaseURL = saved.baseURL
        do {
            let client = try CanvasClient(credentials: saved)
            let user = try await client.currentUser()
            phase = .connected(userName: user.displayName, site: client.baseURL)
        } catch {
            phase = error.isUnauthorized ? .setup(message: error.message) : .failed(message: error.message)
        }
    }

    /// Checks the address and token with Canvas, then saves them.
    /// Returns a message to show when it doesn't work.
    func connect(address: String, token: String) async -> String? {
        do {
            let client = try CanvasClient(baseURL: address, token: token)
            let user = try await client.currentUser()
            try store.save(client.credentials)
            savedBaseURL = client.baseURL
            phase = .connected(userName: user.displayName, site: client.baseURL)
            return nil
        } catch {
            return error.message
        }
    }

    func showSetup() {
        phase = .setup(message: nil)
    }

    func disconnect() {
        try? store.clear()
        savedBaseURL = nil
        phase = .setup(message: nil)
    }
}
