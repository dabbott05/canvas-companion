import CanvasKit
import Foundation
import Observation

/// What the app is showing, and the actions behind it. Mirrors src/renderer/src/App.tsx.
@MainActor
@Observable
final class AppModel {
    enum Phase: Equatable {
        case loading
        case setup(message: String?)
        case failed(message: String)
        case dashboard
    }

    private(set) var phase: Phase = .loading
    /// The last dashboard loaded. It stays on screen while a refresh runs, and when one fails.
    private(set) var dashboard: DashboardData?
    private(set) var isRefreshing = false
    /// Why the last refresh failed, while the older dashboard is still on screen.
    private(set) var refreshError: String?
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

    /// Runs at launch: finds the saved connection and loads the dashboard.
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
        await refresh()
    }

    /// Loads the dashboard again. If that fails, an older dashboard stays on screen with
    /// an error, except when Canvas rejects the token: then it's back to the connect screen.
    /// A cancelled refresh changes nothing on screen.
    func refresh() async {
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }
        do {
            guard let credentials = try store.load() else {
                phase = .setup(message: nil)
                return
            }
            let client = try CanvasClient(credentials: credentials)
            dashboard = try await client.dashboard()
            refreshError = nil
            phase = .dashboard
        } catch {
            if error.isCancelled, dashboard != nil {
                return
            } else if error.isUnauthorized {
                phase = .setup(message: error.message)
            } else if dashboard != nil {
                refreshError = error.message
                phase = .dashboard
            } else {
                phase = .failed(message: error.message)
            }
        }
    }

    /// Checks the address and token with Canvas, saves them, then loads the dashboard.
    /// Returns a message to show when they don't work.
    func connect(address: String, token: String) async -> String? {
        do {
            let client = try CanvasClient(baseURL: address, token: token)
            _ = try await client.currentUser()
            try store.save(client.credentials)
            savedBaseURL = client.baseURL
        } catch {
            return error.message
        }
        dashboard = nil
        refreshError = nil
        phase = .loading
        await refresh()
        return nil
    }

    /// Forgets the token and anything loaded with it.
    func disconnect() {
        try? store.clear()
        dashboard = nil
        refreshError = nil
        savedBaseURL = nil
        phase = .setup(message: nil)
    }
}
