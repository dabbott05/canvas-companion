import Foundation

// What the Pages page and each page show: the pages instructors write in Canvas, read through
// `RichText` so they show safely.

/// One page in the course's list of pages.
public struct WikiPageSummary: Sendable, Equatable, Identifiable {
    /// The page's name in its address ("lab-safety"). Canvas uses it instead of an id.
    public var url: String
    public var title: String
    public var updatedAt: Date?
    /// The page the course's Home shows.
    public var isFrontPage: Bool
    /// Why you can't open it yet, while you can't.
    public var lock: ContentLock?
    /// The page in Canvas.
    public var htmlURL: URL

    public var id: String { url }
}

/// One page with its text.
public struct WikiPage: Sendable, Equatable {
    public var summary: WikiPageSummary
    /// Empty while the page is locked for you: Canvas leaves the text out.
    public var body: RichText
}

extension CanvasClient {
    /// The course's pages: the front page first, then by title. Canvas refuses this when the
    /// course's Pages section is turned off, though each page still opens on its own.
    public func pages(courseID: Int) async throws(CanvasError) -> [WikiPageSummary] {
        let found: [Lenient<RawWikiPage>] = try await getAll(
            "/api/v1/courses/\(courseID)/pages",
            query: [URLQueryItem(name: "sort", value: "title")]
        )
        return found.compactMap(\.value)
            .map { WikiPageSummary($0, courseID: courseID, baseURL: baseURL) }
            .sorted { a, b in
                if a.isFrontPage != b.isFrontPage { return a.isFrontPage }
                return a.title.localizedStandardCompare(b.title) == .orderedAscending
            }
    }

    /// One page, with its text.
    public func page(courseID: Int, url: String) async throws(CanvasError) -> WikiPage {
        let raw: RawWikiPage = try await get("/api/v1/courses/\(courseID)/pages/\(pathSegment(url))")
        return WikiPage(
            summary: WikiPageSummary(raw, courseID: courseID, baseURL: baseURL),
            body: RichText(html: raw.body, baseURL: baseURL)
        )
    }
}

extension WikiPageSummary {
    init(_ raw: RawWikiPage, courseID: Int, baseURL: URL) {
        url = raw.url
        title = raw.title.flatMap { $0.isEmpty ? nil : $0 } ?? raw.url
        updatedAt = parseCanvasDate(raw.updatedAt)
        isFrontPage = raw.frontPage == true
        lock = ContentLock(lockedForUser: raw.lockedForUser, info: raw.lockInfo?.value)
        htmlURL = canvasLink(raw.htmlUrl, on: baseURL)
            ?? baseURL.appending(path: "courses/\(courseID)/pages").appending(path: raw.url)
    }
}

extension ContentLock {
    /// What Canvas says about something locked for you, or nil when it isn't.
    init?(lockedForUser: Bool?, info: RawLockInfo?) {
        guard lockedForUser == true else { return nil }
        self.init(
            unlockAt: parseCanvasDate(info?.unlockAt),
            module: info?.contextModule?.value?.name,
            closedAt: parseCanvasDate(info?.lockAt)
        )
    }
}

/// Text as one part of a URL path, with everything but letters, digits and `-._~` escaped.
func pathSegment(_ text: String) -> String {
    let unreserved = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")
    return text.addingPercentEncoding(withAllowedCharacters: unreserved) ?? text
}
