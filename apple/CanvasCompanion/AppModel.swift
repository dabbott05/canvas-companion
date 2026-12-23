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
    /// The last refresh couldn't reach Canvas at all, so the dashboard on screen is from the last sync.
    private(set) var isOffline = false
    /// The last Canvas address used, to prefill the connect form.
    private(set) var savedBaseURL: URL?

    /// The courses opened since the app started, so going back to one shows it straight away.
    @ObservationIgnored private var coursePages: [Int: CoursePage] = [:]

    private let store: any CredentialStore
    /// Where the last dashboard is saved between launches. Nil keeps nothing on the device.
    private let cache: DashboardCache?

    init(store: any CredentialStore = AppModel.defaultStore(), cache: DashboardCache? = .standard) {
        self.store = store
        self.cache = cache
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

    /// Runs at launch: finds the saved connection, shows the dashboard saved last time straight
    /// away if there is one, then loads a fresh one.
    func start() async {
        if dashboard == nil { phase = .loading }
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
        if dashboard == nil, let lastTime = cache?.load(for: saved.baseURL) {
            dashboard = lastTime
            phase = .dashboard
        }
        await refresh()
    }

    /// Loads the dashboard again and saves it on the device. If that fails, an older dashboard
    /// stays on screen with an error (or as "offline" when Canvas can't be reached), except when
    /// Canvas rejects the token: then it's back to the connect screen. A cancelled refresh
    /// changes nothing on screen.
    func refresh() async {
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }
        // Normally runs once. If you disconnect or connect another account while it's loading,
        // what it loaded is dropped, so it never shows or saves the wrong account's data.
        while true {
            var credentials: CanvasCredentials?
            do {
                credentials = try store.load()
                guard let credentials else {
                    phase = .setup(message: nil)
                    return
                }
                let fresh = try await CanvasClient(credentials: credentials).dashboard()
                if accountChanged(since: credentials) { continue }
                dashboard = fresh
                refreshError = nil
                isOffline = false
                phase = .dashboard
                try? cache?.save(fresh)
            } catch {
                if let credentials, accountChanged(since: credentials) { continue }
                if error.isCancelled, dashboard != nil {
                    return
                } else if error.isUnauthorized {
                    phase = .setup(message: error.message)
                } else if dashboard != nil {
                    refreshError = error.message
                    isOffline = error.isUnreachable
                    phase = .dashboard
                } else {
                    phase = .failed(message: error.message)
                }
            }
            return
        }
    }

    /// The page for a course, kept until you disconnect or connect another account.
    /// Nil when the saved connection can't be read.
    func coursePage(for course: CourseSummary) -> CoursePage? {
        if let page = coursePages[course.id] { return page }
        guard let saved = try? store.load(), let client = try? CanvasClient(credentials: saved) else { return nil }
        let page = CoursePage(courseID: course.id, courseName: course.name, client: client)
        coursePages[course.id] = page
        return page
    }

    /// Loads a course's page if it hasn't loaded yet.
    func open(_ page: CoursePage) async {
        await page.open()
        await reconnectIfNeeded(page)
    }

    /// Loads a course's page again, and the dashboard, where its grade and due dates come from.
    func refresh(_ page: CoursePage) async {
        async let dashboard: Void = refresh()
        await page.load()
        await dashboard
        await reconnectIfNeeded(page)
    }

    /// Loads a course's assignments and grades if they haven't loaded yet.
    func openWork(_ page: CoursePage) async {
        await page.openWork()
        await reconnectIfNeeded(page)
    }

    /// Loads a course's assignments and grades again.
    func refreshWork(_ page: CoursePage) async {
        await page.loadWork()
        await reconnectIfNeeded(page)
    }

    /// Loads an assignment's page if it hasn't loaded yet.
    func openAssignment(_ assignmentID: Int, in page: CoursePage) async {
        await page.openDetails(for: assignmentID)
        await reconnectIfNeeded(page)
    }

    /// Loads an assignment's page again, and the course's assignments and grades it came from.
    func refreshAssignment(_ assignmentID: Int, in page: CoursePage) async {
        async let work: Void = page.loadWork()
        await page.loadDetails(for: assignmentID)
        await work
        await reconnectIfNeeded(page)
    }

    /// Loads a course's announcements if they haven't loaded yet.
    func openAnnouncements(_ page: CoursePage) async {
        await page.openAnnouncements()
        await reconnectIfNeeded(page)
    }

    /// Loads a course's announcements for one announcement's page, and again if it isn't there yet.
    func openAnnouncement(_ id: Int, in page: CoursePage) async {
        await page.openAnnouncement(id)
        await reconnectIfNeeded(page)
    }

    /// Loads a course's announcements again.
    func refreshAnnouncements(_ page: CoursePage) async {
        await page.loadAnnouncements()
        await reconnectIfNeeded(page)
    }

    /// Loads a course's syllabus if it hasn't loaded yet.
    func openSyllabus(_ page: CoursePage) async {
        await page.openSyllabus()
        await reconnectIfNeeded(page)
    }

    /// Loads a course's syllabus again.
    func refreshSyllabus(_ page: CoursePage) async {
        await page.loadSyllabus()
        await reconnectIfNeeded(page)
    }

    /// Loads a course's modules if they haven't loaded yet.
    func openModules(_ page: CoursePage) async {
        await page.openModules()
        await reconnectIfNeeded(page)
    }

    /// Loads a course's modules again.
    func refreshModules(_ page: CoursePage) async {
        await page.loadModules()
        await reconnectIfNeeded(page)
    }

    /// Loads a course's list of pages if it hasn't loaded yet.
    func openPages(_ page: CoursePage) async {
        await page.openPages()
        await reconnectIfNeeded(page)
    }

    /// Loads a course's list of pages again.
    func refreshPages(_ page: CoursePage) async {
        await page.loadPages()
        await reconnectIfNeeded(page)
    }

    /// Loads one of a course's pages if it hasn't loaded yet.
    func openWikiPage(_ url: String, in page: CoursePage) async {
        await page.openWikiPage(url)
        await reconnectIfNeeded(page)
    }

    /// Loads one of a course's pages again.
    func refreshWikiPage(_ url: String, in page: CoursePage) async {
        await page.loadWikiPage(url)
        await reconnectIfNeeded(page)
    }

    /// Loads a course's folders and files if they haven't loaded yet.
    func openFiles(_ page: CoursePage) async {
        await page.openFiles()
        await reconnectIfNeeded(page)
    }

    /// Loads a course's folders and files again.
    func refreshFiles(_ page: CoursePage) async {
        await page.loadFiles()
        await reconnectIfNeeded(page)
    }

    /// If Canvas rejected the token, refreshing the dashboard leads to the connect screen.
    /// Not when the dashboard has already found that out.
    private func reconnectIfNeeded(_ page: CoursePage) async {
        if page.isUnauthorized, phase == .dashboard, coursePages[page.courseID] === page { await refresh() }
    }

    /// You disconnected or connected another account since `credentials` were read.
    private func accountChanged(since credentials: CanvasCredentials) -> Bool {
        (try? store.load()) != credentials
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
        cache?.clear()
        coursePages = [:]
        dashboard = nil
        refreshError = nil
        isOffline = false
        phase = .loading
        await refresh()
        return nil
    }

    /// Forgets the token and anything loaded with it, including the dashboard saved on the device.
    func disconnect() {
        try? store.clear()
        cache?.clear()
        coursePages = [:]
        dashboard = nil
        refreshError = nil
        isOffline = false
        savedBaseURL = nil
        phase = .setup(message: nil)
    }
}
