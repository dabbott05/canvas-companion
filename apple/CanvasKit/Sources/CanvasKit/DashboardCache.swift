import Foundation

/// The last dashboard loaded, kept on this device so the app can show it straight away at launch
/// and while offline (#15).
///
/// It holds what the dashboard shows (courses, grades, due dates, announcements) as JSON, never
/// the token. It's only used for the Canvas site it came from, and the app deletes it when you
/// disconnect or connect another account.
public struct DashboardCache: Sendable {
    public let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    /// In the app's Application Support folder, which is inside the app's sandbox and kept
    /// out of device backups, since everything in it can be loaded from Canvas again.
    public static var standard: DashboardCache {
        DashboardCache(fileURL: URL.applicationSupportDirectory.appending(path: "CanvasCompanion/last-dashboard.json"))
    }

    /// The saved dashboard for this Canvas site, if there is one. A file that can't be read,
    /// or that came from another site, is deleted.
    public func load(for baseURL: URL) -> DashboardData? {
        guard let bytes = try? Data(contentsOf: fileURL) else { return nil }
        guard let data = try? CanvasJSON.decoder().decode(DashboardData.self, from: bytes),
              data.baseURL.absoluteString == baseURL.absoluteString
        else {
            clear()
            return nil
        }
        return data
    }

    /// Replaces the saved dashboard. Writes a whole new file, so a crash midway can't leave half of one.
    public func save(_ data: DashboardData) throws(CanvasError) {
        do {
            var folder = fileURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try folder.setResourceValues(values)
            try CanvasJSON.encoder().encode(data).write(to: fileURL, options: .atomic)
        } catch {
            throw CanvasError("Couldn't save the dashboard on this device: \(error.localizedDescription)")
        }
    }

    /// Deletes the saved dashboard, if there is one.
    public func clear() {
        try? FileManager.default.removeItem(at: fileURL)
    }
}
