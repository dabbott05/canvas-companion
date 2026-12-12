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

    var body: some View {
        NavigationStack {
            switch model.phase {
            case .loading:
                ProgressView("Loading your courses…")
            case .setup(let message):
                SetupView(message: message)
            case .dashboard:
                if let dashboard = model.dashboard {
                    DashboardView(data: dashboard)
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
        .sheet(isPresented: $showingSettings) {
            SettingsSheet(isPresented: $showingSettings)
        }
    }
}
