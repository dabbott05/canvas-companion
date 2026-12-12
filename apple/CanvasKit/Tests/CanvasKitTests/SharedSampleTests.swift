import Foundation
import Testing
@testable import CanvasKit

/// The sample dashboard the TypeScript app wrote (`npm run sample:update`), read by the Swift
/// types. It keeps the two apps' data in the same shape, and their counting rules the same.
@Suite("Shared sample with the TypeScript app")
struct SharedSampleTests {
    static let sampleURL = URL(filePath: #filePath)
        .deletingLastPathComponent() // CanvasKitTests
        .deletingLastPathComponent() // Tests
        .deletingLastPathComponent() // CanvasKit
        .deletingLastPathComponent() // apple
        .deletingLastPathComponent() // repository root
        .appending(path: "src/renderer/src/dev/sample-dashboard.json")

    func sample() throws -> DashboardData {
        try CanvasJSON.decoder().decode(DashboardData.self, from: Data(contentsOf: Self.sampleURL))
    }

    @Test("The Swift types read the TypeScript app's dashboard")
    func decodes() throws {
        let data = try sample()
        #expect(data.userName == "Sam")
        #expect(data.baseURL == URL(string: "https://canvas.example.edu"))
        #expect(!data.courses.isEmpty && !data.due.isEmpty && !data.missing.isEmpty && !data.announcements.isEmpty)
        #expect(data.due.contains { $0.kind == .peerReview })
        #expect(data.due.contains { $0.courseID == nil && $0.url == nil })
        #expect(data.missing.contains { $0.dueAt == nil })
    }

    @Test("Swift counts each course's work due this week the same way TypeScript did")
    func sameDueCounts() throws {
        let data = try sample()
        for course in data.courses {
            let swiftCount = data.due.count { $0.courseID == course.id && $0.isDueThisWeek(now: data.fetchedAt) }
            #expect(swiftCount == course.dueThisWeek, "\(course.name)")
        }
        let view = data.filtered(by: DashboardFilter(), now: data.fetchedAt)
        #expect(view.dueThisWeek == view.courses.reduce(0) { $0 + $1.dueThisWeek })
    }

    @Test("Dates are written like JavaScript's toISOString(), rounded to the millisecond")
    func dateFormat() {
        let noon = isoDate("2026-12-09T18:00:00Z")
        #expect(CanvasJSON.isoMilliseconds(noon) == "2026-12-09T18:00:00.000Z")
        #expect(CanvasJSON.isoMilliseconds(noon.addingTimeInterval(0.7949999)) == "2026-12-09T18:00:00.795Z")
        #expect(CanvasJSON.isoMilliseconds(noon.addingTimeInterval(59.9996)) == "2026-12-09T18:01:00.000Z")
    }

    @Test("Writing and reading back gives the same dashboard")
    func roundTrip() throws {
        let data = try sample()
        let copy = try CanvasJSON.decoder().decode(DashboardData.self, from: CanvasJSON.encoder().encode(data))
        #expect(copy == data)
    }
}
