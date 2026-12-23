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

    /// Assignments and grades, for the Assignments and Grades pages. They load when one of
    /// those first opens, not with the overview.
    public private(set) var work = CoursePart<CourseWork>()
    public private(set) var isLoadingWork = false
    /// Each assignment's own page, once opened.
    private var assignments: [Int: CoursePart<AssignmentDetails>] = [:]
    public private(set) var loadingAssignments: Set<Int> = []

    /// Every announcement, newest first, for the Announcements page and each announcement's.
    public private(set) var announcements = CoursePart<[CourseAnnouncement]>()
    public private(set) var isLoadingAnnouncements = false
    public private(set) var syllabus = CoursePart<Syllabus>()
    public private(set) var isLoadingSyllabus = false

    private let courseName: String
    private let client: CanvasClient

    public init(courseID: Int, courseName: String, client: CanvasClient) {
        self.courseID = courseID
        self.courseName = courseName
        self.client = client
    }

    /// Why something on the overview couldn't load, if anything. Parts Canvas refuses don't count.
    public var error: CanvasError? {
        let errors = [tabs.error, teachers.error, latestAnnouncement.error].compactMap { $0 }
        return errors.first(where: \.isUnauthorized) ?? errors.first
    }

    /// Canvas rejected the token for something on any of the course's pages.
    public var isUnauthorized: Bool {
        let errors = [tabs.error, teachers.error, latestAnnouncement.error, work.error, announcements.error, syllabus.error]
            + assignments.values.map(\.error)
        return errors.contains { $0?.isUnauthorized == true }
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

    /// Loads assignments and grades the first time, and again if they didn't load last time.
    public func openWork() async {
        guard !work.isSettled else { return }
        await loadWork()
    }

    /// Loads assignments and grades again, keeping what's there until they arrive.
    public func loadWork() async {
        let (client, courseID) = (client, courseID)
        await fill(\.work, loading: \.isLoadingWork) { () async throws(CanvasError) in try await client.courseWork(courseID: courseID) }
    }

    /// Loads the announcements the first time, and again if they didn't load last time.
    public func openAnnouncements() async {
        guard !announcements.isSettled else { return }
        await loadAnnouncements()
    }

    /// Loads the announcements for one announcement's page: the first time, and again when that
    /// one isn't in the list, since it may have been posted after the list loaded.
    public func openAnnouncement(_ id: Int) async {
        if announcements.isSettled, announcements.value?.contains(where: { $0.id == id }) != false { return }
        await loadAnnouncements()
    }

    /// Loads the announcements again, keeping what's there until they arrive.
    public func loadAnnouncements() async {
        let (client, courseID) = (client, courseID)
        await fill(\.announcements, loading: \.isLoadingAnnouncements) { () async throws(CanvasError) in
            try await client.announcements(courseID: courseID)
        }
    }

    /// Loads the syllabus the first time, and again if it didn't load last time.
    public func openSyllabus() async {
        guard !syllabus.isSettled else { return }
        await loadSyllabus()
    }

    /// Loads the syllabus again, keeping what's there until it arrives.
    public func loadSyllabus() async {
        let (client, courseID) = (client, courseID)
        await fill(\.syllabus, loading: \.isLoadingSyllabus) { () async throws(CanvasError) in try await client.syllabus(courseID: courseID) }
    }

    /// Loads one part, unless it's already loading.
    private func fill<T: Sendable>(
        _ part: ReferenceWritableKeyPath<CoursePage, CoursePart<T>>,
        loading: ReferenceWritableKeyPath<CoursePage, Bool>,
        _ fetch: @Sendable () async throws(CanvasError) -> T
    ) async {
        guard !self[keyPath: loading] else { return }
        self[keyPath: loading] = true
        defer { self[keyPath: loading] = false }
        let loaded = await result(fetch)
        self[keyPath: part].finish(loaded)
    }

    /// An assignment's own page, or an empty part before it's opened.
    public func details(for assignmentID: Int) -> CoursePart<AssignmentDetails> {
        assignments[assignmentID] ?? CoursePart()
    }

    /// Loads an assignment's page the first time it's opened, and again if it didn't load.
    public func openDetails(for assignmentID: Int) async {
        guard !details(for: assignmentID).isSettled else { return }
        await loadDetails(for: assignmentID)
    }

    /// Loads an assignment's page again, keeping what's there until it arrives.
    public func loadDetails(for assignmentID: Int) async {
        guard !loadingAssignments.contains(assignmentID) else { return }
        loadingAssignments.insert(assignmentID)
        defer { loadingAssignments.remove(assignmentID) }
        let (client, courseID) = (client, courseID)
        let loaded = await result { () async throws(CanvasError) in
            try await client.assignmentDetails(courseID: courseID, assignmentID: assignmentID)
        }
        var part = details(for: assignmentID)
        part.finish(loaded)
        assignments[assignmentID] = part
    }
}

private func result<T: Sendable>(_ work: @Sendable () async throws(CanvasError) -> T) async -> Result<T, CanvasError> {
    do {
        return .success(try await work())
    } catch {
        return .failure(error)
    }
}
