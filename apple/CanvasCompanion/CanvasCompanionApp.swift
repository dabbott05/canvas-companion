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

struct RootView: View {
    @Environment(AppModel.self) private var model
    @State private var showingSettings = false
    @State private var path: [CourseRoute] = []

    var body: some View {
        NavigationStack(path: $path) {
            root.navigationDestination(for: CourseRoute.self) { CourseView(courseID: $0.courseID) }
        }
        // A course page can't stay open over the connect screen, or over another account.
        .onChange(of: model.phase) { _, phase in
            if phase != .dashboard { path = [] }
        }
        .sheet(isPresented: $showingSettings) {
            SettingsSheet(isPresented: $showingSettings)
        }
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
                DashboardView(data: dashboard, openCourse: { path = [CourseRoute(courseID: $0)] })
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
