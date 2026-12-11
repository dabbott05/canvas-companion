import SwiftUI

/// Placeholder until the dashboard is ported: shows that the connection works.
struct HomeView: View {
    @Environment(AppModel.self) private var model
    let userName: String
    let site: URL

    var body: some View {
        ContentUnavailableView {
            Label("Hi, \(userName)", systemImage: "graduationcap")
        } description: {
            Text("Connected to \(site.host() ?? site.absoluteString). Your dashboard is coming next.")
        } actions: {
            Button("Disconnect", role: .destructive) { model.disconnect() }
        }
        .navigationTitle("Canvas Companion")
        .toolbar {
            ToolbarItem {
                Button("Refresh", systemImage: "arrow.clockwise") { Task { await model.start() } }
            }
        }
    }
}
