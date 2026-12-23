import SwiftUI

@main
struct CanvasCompanionApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .task { await model.start() }
        }
        #if os(macOS)
        .defaultSize(width: 1180, height: 820)
        #endif
    }
}

/// Where you can go from the dashboard. Each holds only ids, so a page always shows the
/// latest data for them.
enum Route: Hashable {
    case course(Int)
    case assignments(courseID: Int)
    case grades(courseID: Int)
    case assignment(courseID: Int, assignmentID: Int)
    case announcements(courseID: Int)
    case announcement(courseID: Int, announcementID: Int)
    case syllabus(courseID: Int)
    case modules(courseID: Int)
    case pages(courseID: Int)
    /// A page by its name in its address ("lab-safety").
    case page(courseID: Int, url: String)
    /// A folder of files; nil for the course's top folder.
    case files(courseID: Int, folderID: Int?)
}

struct RootView: View {
    @Environment(AppModel.self) private var model
    @State private var showingSettings = false
    @State private var path: [Route] = []

    var body: some View {
        NavigationStack(path: $path) {
            root.navigationDestination(for: Route.self) { route in
                switch route {
                case .course(let id): CourseView(courseID: id)
                case .assignments(let id): AssignmentsView(courseID: id)
                case .grades(let id): GradesView(courseID: id)
                case .assignment(let courseID, let assignmentID): AssignmentView(courseID: courseID, assignmentID: assignmentID)
                case .announcements(let id): AnnouncementsView(courseID: id)
                case .announcement(let courseID, let announcementID): AnnouncementView(courseID: courseID, announcementID: announcementID)
                case .syllabus(let id): SyllabusView(courseID: id)
                case .modules(let id): ModulesView(courseID: id)
                case .pages(let id): PagesView(courseID: id)
                case .page(let courseID, let url): WikiPageView(courseID: courseID, url: url)
                case .files(let courseID, let folderID): FilesView(courseID: courseID, folderID: folderID)
                }
            }
        }
        .background {
            // Escape goes back a page, like the Back button. In a search field it leaves the field first.
            Button("Back") { goBack() }
                .keyboardShortcut(.cancelAction)
                .disabled(path.isEmpty)
                .opacity(0)
                .accessibilityHidden(true)
        }
        // A course page can't stay open over the connect screen, or over another account.
        .onChange(of: model.phase) { _, phase in
            if phase != .dashboard { path = [] }
        }
        .sheet(isPresented: $showingSettings) {
            SettingsSheet(isPresented: $showingSettings)
        }
    }

    private func goBack() {
        #if os(macOS)
        if let window = NSApp.keyWindow, let editor = window.firstResponder as? NSTextView, editor.isFieldEditor {
            window.makeFirstResponder(nil)
            return
        }
        #endif
        if !path.isEmpty { path.removeLast() }
    }

    @ViewBuilder
    private var root: some View {
        switch model.phase {
        case .loading:
            ProgressView("Loading your courses…")
        case .setup(let message):
            SetupView(message: message)
        case .dashboard:
            if let dashboard = model.dashboard {
                DashboardView(data: dashboard, openCourse: { path = [.course($0)] })
            }
        case .failed(let message):
            ContentUnavailableView {
                Label("Couldn't load your dashboard", systemImage: "wifi.exclamationmark")
            } description: {
                Text(message)
            } actions: {
                Button(model.isRefreshing ? "Trying…" : "Try again") { Task { await model.refresh() } }
                    .buttonStyle(.borderedProminent)
                    .disabled(model.isRefreshing)
                Button("Canvas settings") { showingSettings = true }
            }
        }
    }
}
