import Foundation
import Testing
@testable import CanvasKit

@Suite("Saved dashboard")
final class DashboardCacheTests {
    /// Each test gets its own temporary folder, deleted afterwards.
    let folder = FileManager.default.temporaryDirectory.appending(path: "DashboardCacheTests-\(UUID().uuidString)")
    /// A cache whose folder doesn't exist yet.
    lazy var cache = DashboardCache(fileURL: folder.appending(path: "CanvasCompanion/last-dashboard.json"))

    deinit {
        try? FileManager.default.removeItem(at: folder)
    }

    /// The shared sample: dates already in milliseconds, so it survives saving unchanged.
    func sample() throws -> DashboardData {
        try CanvasJSON.decoder().decode(DashboardData.self, from: Data(contentsOf: SharedSampleTests.sampleURL))
    }

    var fileExists: Bool { FileManager.default.fileExists(atPath: cache.fileURL.path()) }

    @Test("Saves and loads the same dashboard for the same Canvas site")
    func roundTrip() throws {
        let data = try sample()
        try cache.save(data)
        #expect(cache.load(for: data.baseURL) == data)
        // Saving again replaces it.
        var newer = data
        newer.userName = "Alex"
        try cache.save(newer)
        #expect(cache.load(for: data.baseURL)?.userName == "Alex")
    }

    @Test("Nothing saved yet")
    func nothingSaved() {
        #expect(cache.load(for: URL(string: "https://canvas.example.edu")!) == nil)
    }

    @Test("A dashboard from another Canvas site isn't shown, and is deleted")
    func otherSite() throws {
        try cache.save(sample())
        #expect(cache.load(for: URL(string: "https://other.instructure.com")!) == nil)
        #expect(!fileExists)
    }

    @Test("A file it can't read is deleted", arguments: ["not json", #"{"userName": "Sam"}"#])
    func unreadable(contents: String) throws {
        try cache.save(sample())
        try Data(contents.utf8).write(to: cache.fileURL)
        #expect(cache.load(for: URL(string: "https://canvas.example.edu")!) == nil)
        #expect(!fileExists)
    }

    @Test("Clear deletes it, and clearing again is fine")
    func clear() throws {
        let data = try sample()
        try cache.save(data)
        cache.clear()
        #expect(!fileExists)
        #expect(cache.load(for: data.baseURL) == nil)
        cache.clear()
    }

    @Test("Creates its folder and keeps it out of device backups")
    func keptOutOfBackups() throws {
        try cache.save(sample())
        let values = try cache.fileURL.deletingLastPathComponent().resourceValues(forKeys: [.isExcludedFromBackupKey])
        #expect(values.isExcludedFromBackup == true)
    }

    @Test("Says when it can't save")
    func cantSave() throws {
        // A file where the folder should be.
        let blocked = folder
        try Data().write(to: blocked)
        let cache = DashboardCache(fileURL: blocked.appending(path: "last-dashboard.json"))
        let error = #expect(throws: CanvasError.self) { try cache.save(sample()) }
        #expect(error?.message.hasPrefix("Couldn't save the dashboard on this device") == true)
    }

    @Test("The standard place is the app's own Application Support folder")
    func standardPlace() {
        #expect(DashboardCache.standard.fileURL.path().hasPrefix(URL.applicationSupportDirectory.path()))
        #expect(DashboardCache.standard.fileURL.lastPathComponent == "last-dashboard.json")
    }
}
