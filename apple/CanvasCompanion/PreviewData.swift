#if DEBUG
import CanvasKit
import Foundation

extension DashboardData {
    /// The sample dashboard the web preview uses (`npm run sample:update` writes it), with its
    /// dates moved so its "today" is today. For SwiftUI previews only. It's read from the
    /// repository, so it's nil wherever the source folder can't be read.
    static var preview: DashboardData? {
        let url = URL(filePath: #filePath)
            .deletingLastPathComponent() // CanvasCompanion
            .deletingLastPathComponent() // apple
            .deletingLastPathComponent() // repository root
            .appending(path: "src/renderer/src/dev/sample-dashboard.json")
        guard let json = try? Data(contentsOf: url),
              var data = try? CanvasJSON.decoder().decode(DashboardData.self, from: json)
        else { return nil }

        let calendar = Calendar.current
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: data.fetchedAt), to: calendar.startOfDay(for: .now)).day ?? 0
        func move(_ date: Date) -> Date { calendar.date(byAdding: .day, value: days, to: date) ?? date }

        data.fetchedAt = .now
        data.due = data.due.map { item in
            var item = item
            item.dueAt = move(item.dueAt)
            return item
        }
        data.missing = data.missing.map { item in
            var item = item
            item.dueAt = item.dueAt.map(move)
            return item
        }
        data.announcements = data.announcements.map { item in
            var item = item
            item.postedAt = item.postedAt.map(move)
            return item
        }
        return data
    }

    static let previewMissingHelp = "Previews read src/renderer/src/dev/sample-dashboard.json. Run npm run sample:update in the repository to create it."
}
#endif
