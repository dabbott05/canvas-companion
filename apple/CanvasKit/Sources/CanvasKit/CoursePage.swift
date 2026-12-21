import Foundation
import Observation

/// One part of the course page that loads on its own, so a part Canvas refuses or that fails
/// doesn't hide the rest.
public struct CoursePart<Value: Sendable>: Sendable {
    /// What loaded last. It stays while the part loads again, and when that fails.
    public internal(set) var value: Value?
    /// Canvas doesn't let you see this part, or the course doesn't have it.
    public internal(set) var isUnavailable = false
    /// Why the last load failed.
    public internal(set) var error: CanvasError?

    /// Canvas has answered, one way or the other, so there's no need to ask again.
    var isSettled: Bool { (value != nil || isUnavailable) && error == nil }

    /// Takes the result of a load. Being cancelled changes nothing.
    mutating func finish(_ result: Result<Value, CanvasError>) {
        switch result {
        case .success(let value):
            self = CoursePart(value: value)
        case .failure(let error) where error.isCancelled:
            break
        case .failure(let error) where error.isRefused:
            self = CoursePart(isUnavailable: true)
        case .failure(let error):
            isUnavailable = false
            self.error = error
        }
    }
}

/// What one course's page has loaded. The app keeps it for the session, so going back to a
/// course shows it straight away. Nothing here is saved on the device.
@MainActor
@Observable
public final class CoursePage {
    public let courseID: Int
    public private(set) var tabs = CoursePart<[CourseTab]>()
    public private(set) var teachers = CoursePart<[CourseTeacher]>()
    /// The value is nil inside when the course has no announcements.
    public private(set) var latestAnnouncement = CoursePart<Announcement?>()
    public private(set) var isLoading = false

    private let courseName: String
    private let client: CanvasClient

    public init(courseID: Int, courseName: String, client: CanvasClient) {
        self.courseID = courseID
        self.courseName = courseName
        self.client = client
    }

    /// Why something on the page couldn't load, if anything. Parts Canvas refuses don't count.
    public var error: CanvasError? {
        let errors = [tabs.error, teachers.error, latestAnnouncement.error].compactMap { $0 }
        return errors.first(where: \.isUnauthorized) ?? errors.first
    }

    /// Loads the page the first time it's opened, and again if something didn't load last time.
    public func open() async {
        guard !(tabs.isSettled && teachers.isSettled && latestAnnouncement.isSettled) else { return }
        await load()
    }

    /// Loads everything on the page again, keeping what's there until it arrives.
    public func load() async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }

        let (client, courseID, courseName) = (client, courseID, courseName)
        async let tabs = result { () async throws(CanvasError) in try await client.courseTabs(courseID: courseID) }
        async let teachers = result { () async throws(CanvasError) in try await client.courseTeachers(courseID: courseID) }
        async let announcement = result { () async throws(CanvasError) in
            try await client.latestAnnouncement(courseID: courseID, courseName: courseName)
        }
        self.tabs.finish(await tabs)
        self.teachers.finish(await teachers)
        self.latestAnnouncement.finish(await announcement)
    }
}

private func result<T: Sendable>(_ work: @Sendable () async throws(CanvasError) -> T) async -> Result<T, CanvasError> {
    do {
        return .success(try await work())
    } catch {
        return .failure(error)
    }
}
