import Foundation

// What the Announcements and Syllabus pages load from Canvas: text instructors write, read
// through `RichText` so it shows safely.

/// One announcement in a course, with its whole message.
public struct CourseAnnouncement: Sendable, Equatable, Identifiable {
    public var id: Int
    public var title: String
    public var author: String?
    public var postedAt: Date?
    public var message: RichText
    /// The start of the message as plain text, for the list.
    public var preview: String
    /// Canvas says you haven't read it yet.
    public var isUnread: Bool
    public var attachments: [FileLink]
    public var url: URL
}

/// A file in Canvas, opened in the browser.
public struct FileLink: Sendable, Equatable, Identifiable {
    public var id: Int
    public var name: String
    public var url: URL
    /// In bytes.
    public var size: Int?
}

/// The course's syllabus page.
public struct Syllabus: Sendable, Equatable {
    /// Empty when the instructor hasn't written one in Canvas.
    public var body: RichText
    /// When the syllabus is a file the page links to, rather than text on the page: those links.
    public var files: [RichText.Link]
    public var url: URL
}

extension CanvasClient {
    /// Every announcement in the course from the last 5 years, newest first.
    public func announcements(courseID: Int, now: Date = .now) async throws(CanvasError) -> [CourseAnnouncement] {
        let found: [RawAnnouncement] = try await getAll("/api/v1/announcements", query: announcementsQuery(courseID: courseID, now: now))
        return sortedNewestFirst(found.map { CourseAnnouncement(raw: $0, baseURL: baseURL) }, by: \.postedAt)
    }

    /// The announcements request for one course. Canvas only looks at the last 14 days
    /// unless it's given dates, so it gets the last 5 years up to tomorrow.
    func announcementsQuery(courseID: Int, now: Date, latestOnly: Bool = false) -> [URLQueryItem] {
        let day = Date.ISO8601FormatStyle().year().month().day()
        return [URLQueryItem(name: "context_codes[]", value: "course_\(courseID)")]
            + (latestOnly ? [URLQueryItem(name: "latest_only", value: "true")] : [])
            + [
                URLQueryItem(name: "start_date", value: now.addingTimeInterval(-5 * 365 * 86_400).formatted(day)),
                URLQueryItem(name: "end_date", value: now.addingTimeInterval(86_400).formatted(day))
            ]
    }

    /// The syllabus the instructor wrote in Canvas.
    public func syllabus(courseID: Int) async throws(CanvasError) -> Syllabus {
        let course: RawCourse = try await get(
            "/api/v1/courses/\(courseID)",
            query: [URLQueryItem(name: "include[]", value: "syllabus_body")]
        )
        let body = RichText(html: course.syllabusBody, baseURL: baseURL)
        let files = classifySyllabus(course.syllabusBody) == .file ? body.links.filter(\.isFile) : []
        return Syllabus(body: body, files: files, url: baseURL.appending(path: "courses/\(courseID)/assignments/syllabus"))
    }
}

extension CourseAnnouncement {
    init(raw: RawAnnouncement, baseURL: URL) {
        let message = RichText(html: raw.message, baseURL: baseURL)
        // The preview is the message's words: not the titles of images and videos, or code.
        let words = RichText(blocks: message.blocks.filter { block in
            switch block {
            case .image, .embed, .code, .rule: false
            default: true
            }
        })
        self.init(
            id: raw.id,
            title: raw.title,
            author: raw.author?.displayName ?? raw.userName,
            postedAt: parseCanvasDate(raw.postedAt),
            message: message,
            preview: truncate(words.plainText.replacing(/\s+/, with: " ").trimmingCharacters(in: .whitespaces), to: 220),
            isUnread: raw.readState == "unread",
            attachments: (raw.attachments ?? []).compactMap(\.value).compactMap { file in
                guard let url = canvasLink(file.url, on: baseURL) else { return nil }
                return FileLink(id: file.id, name: file.displayName ?? file.filename ?? "File", url: url, size: file.size)
            },
            url: canvasLink(raw.htmlUrl, on: baseURL) ?? baseURL
        )
    }
}
