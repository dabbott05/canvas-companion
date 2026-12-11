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
        .defaultSize(width: 1100, height: 760)
        #endif
    }
}

struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        NavigationStack {
            switch model.phase {
            case .loading:
                ProgressView("Loading your courses…")
            case .setup(let message):
                SetupView(message: message)
            case .connected(let userName, let site):
                HomeView(userName: userName, site: site)
            case .failed(let message):
                ContentUnavailableView {
                    Label("Couldn't load your dashboard", systemImage: "wifi.exclamationmark")
                } description: {
                    Text(message)
                } actions: {
                    Button("Try again") { Task { await model.start() } }
                        .buttonStyle(.borderedProminent)
                    Button("Canvas settings") { model.showSetup() }
                }
            }
        }
    }
}
