import Foundation
import Testing
@testable import CanvasKit

/// One course's modules, pages and files, as Canvas sends them.
private enum ContentFixture {
    static let modules = "/api/v1/courses/401/modules"
    static let moreItems = "/api/v1/courses/401/modules/5/items"
    static let pages = "/api/v1/courses/401/pages"
    static let folders = "/api/v1/courses/401/folders"
    static let files = "/api/v1/courses/401/files"

    // Out of order, as positions can be. Module 5 has too many items to come inline, and the
    // last one can't be read.
    static let modulesJSON = """
        [{"id": 2, "name": "Week 2", "position": 2, "state": "started", "require_sequential_progress": true,
          "requirement_type": "all", "prerequisite_module_ids": [], "items_count": 6, "items": [
            {"id": 21, "position": 1, "title": "Enzyme notes", "type": "Page", "page_url": "enzyme-notes", "indent": 0,
             "html_url": "/courses/401/modules/items/21", "completion_requirement": {"type": "must_view", "completed": true}},
            {"id": 22, "position": 2, "title": "Lab report", "type": "Assignment", "content_id": 52, "indent": 0,
             "html_url": "/courses/401/modules/items/22", "completion_requirement": {"type": "must_submit", "completed": false},
             "content_details": {"due_at": "2026-12-22T04:59:00Z", "points_possible": 20, "locked_for_user": false}},
            {"id": 23, "position": 3, "title": "Enzymes around you", "type": "Discussion", "content_id": 7, "indent": 1,
             "html_url": "/courses/401/modules/items/23", "completion_requirement": {"type": "must_contribute", "completed": false},
             "content_details": {"locked_for_user": true, "lock_info": {"asset_string": "discussion_topic_7", "context_module": {"id": 2, "name": "Week 2"}}}},
            {"id": 24, "position": 4, "title": "Quiz 2", "type": "Quiz", "content_id": 8, "indent": 9,
             "html_url": "/courses/401/modules/items/24", "completion_requirement": {"type": "min_score", "min_score": "8", "completed": false},
             "content_details": {"locked_for_user": true, "lock_info": {"asset_string": "quiz_8", "unlock_at": "2026-12-23T14:00:00Z"}}},
            {"id": 25, "position": 5, "title": "Old worksheet", "type": "File", "content_id": 99,
             "html_url": "/courses/401/modules/items/25",
             "content_details": {"locked_for_user": true, "lock_info": {"asset_string": "attachment_99", "lock_at": "2026-12-01T05:00:00Z", "can_view": true}}},
            {"id": 26, "position": 6, "title": "Mystery", "type": "Something new", "html_url": "/courses/401/modules/items/26",
             "completion_requirement": {"type": "must_mark_done"}}
          ]},
         {"id": 1, "name": "Week 1", "position": 1, "state": "completed", "require_sequential_progress": false,
          "requirement_type": "all", "items_count": 6, "items": [
            {"id": 13, "position": 3, "title": "Cell quiz", "type": "Quiz", "content_id": 5,
             "html_url": "/courses/401/modules/items/13", "completion_requirement": {"type": "min_percentage", "min_percentage": 80, "completed": true}},
            {"id": 11, "position": 1, "title": "Before class", "type": "SubHeader", "indent": 0},
            {"id": 12, "position": 2, "title": "Cells on the web", "type": "ExternalUrl", "external_url": "https://example.org/cells",
             "html_url": "/api/v1/courses/401/module_item_redirect/12", "new_tab": true,
             "completion_requirement": {"type": "must_view", "completed": true}},
            {"id": 14, "position": 4, "title": "Bad link", "type": "ExternalUrl", "external_url": "javascript:alert(1)",
             "html_url": "/api/v1/courses/401/module_item_redirect/14"},
            {"id": 15, "position": 5, "title": "", "type": "ExternalTool", "content_id": 3, "html_url": "/courses/401/modules/items/15",
             "content_details": {"locked_for_user": true, "lock_info": {"unlock_at": "2026-12-23T14:00:00Z", "context_module": {"id": 1, "name": "Week 1"}}}},
            {"id": "not a number", "title": "Broken"}
          ]},
         {"id": 4, "name": "Final review", "position": 4, "state": "locked", "unlock_at": "2026-12-01T05:00:00Z",
          "prerequisite_module_ids": [1, 3, 999], "items_count": 1, "items": [
            {"id": 41, "position": 1, "title": "Review guide", "type": "Page", "page_url": "review-guide",
             "html_url": "/courses/401/modules/items/41",
             "content_details": {"locked_for_user": true, "lock_info": {"context_module": {"id": 4, "name": "Final review"}}}}
          ]},
         {"id": 3, "name": "Week 3", "position": 3, "state": "locked", "unlock_at": "2026-12-28T05:00:00Z",
          "prerequisite_module_ids": [2], "items_count": 1, "items": [
            {"id": 31, "position": 1, "title": "Respiration", "type": "Page", "page_url": "respiration",
             "html_url": "/courses/401/modules/items/31"}
          ]},
         {"id": 5, "name": "Readings", "position": 5, "state": "unlocked", "items_count": 2, "unlock_at": 12},
         {"id": 6, "name": ["not", "a", "name"], "position": 6}]
        """

    static let moreItemsJSON = """
        [{"id": 52, "position": 2, "title": "Chapter 9", "type": "File", "content_id": 77, "html_url": "/courses/401/modules/items/52"},
         {"id": 51, "position": 1, "title": "Chapter 8", "type": "File", "content_id": 76, "html_url": "/courses/401/modules/items/51"}]
        """

    static let pagesJSON = """
        [{"url": "week-10-notes", "title": "Week 10 notes", "updated_at": "2026-12-10T15:00:00Z", "front_page": false,
          "html_url": "/courses/401/pages/week-10-notes", "locked_for_user": false},
         {"url": "week-2-notes", "title": "Week 2 notes", "updated_at": "2026-09-10T15:00:00Z", "front_page": false,
          "html_url": "/courses/401/pages/week-2-notes", "locked_for_user": true,
          "lock_info": {"asset_string": "wiki_page_3", "context_module": {"id": 3, "name": "Week 3"}}},
         {"url": "start-here", "title": "Start here", "front_page": true, "html_url": "/courses/401/pages/start-here"},
         {"title": "No address"}]
        """

    static let pageJSON = """
        {"url": "start-here", "title": "Start here", "front_page": true, "html_url": "/courses/401/pages/start-here",
         "updated_at": "2026-12-10T15:00:00Z", "locked_for_user": false,
         "body": "<h2>Welcome</h2><p>Read the <a href='/courses/401/pages/week-2-notes'>notes</a>.</p><script>track()</script>"}
        """

    static let lockedPageJSON = """
        {"url": "caf\\u00e9 notes", "title": "Caf\\u00e9 notes", "html_url": "/courses/401/pages/caf%C3%A9%20notes",
         "locked_for_user": true, "lock_info": {"asset_string": "wiki_page_9", "unlock_at": "2026-12-23T14:00:00Z"},
         "lock_explanation": "This page is locked until <b>Dec 23</b>."}
        """

    // Hidden folders only open from a link, so they and what's in them are left out.
    static let foldersJSON = """
        [{"id": 300, "name": "course files", "parent_folder_id": null, "hidden_for_user": false, "locked_for_user": false},
         {"id": 302, "name": "Week 10", "parent_folder_id": 301, "updated_at": "2026-12-01T15:00:00Z"},
         {"id": 301, "name": "Lectures", "parent_folder_id": 300},
         {"id": 303, "name": "Week 2", "parent_folder_id": 301},
         {"id": 304, "name": "Answers", "parent_folder_id": 300, "hidden_for_user": true},
         {"id": 305, "name": "Inside answers", "parent_folder_id": 304},
         {"id": 306, "name": "Exams", "parent_folder_id": 300, "locked_for_user": true, "unlock_at": "2027-01-05T14:00:00Z"},
         {"id": 307, "name": "Old quizzes", "parent_folder_id": 300, "locked_for_user": true,
          "unlock_at": "2026-11-12T14:00:00Z", "lock_at": "2026-12-15T05:00:00Z"},
         {"id": "odd"}]
        """

    static let filesJSON = """
        [{"id": 1, "folder_id": 300, "display_name": "syllabus.pdf", "size": 120000, "mime_class": "pdf",
          "modified_at": "2026-08-20T15:00:00Z", "url": "https://files.example/1?verifier=secret"},
         {"id": 2, "folder_id": 302, "display_name": "Lecture 10.pptx", "size": 5400000, "mime_class": "ppt"},
         {"id": 3, "folder_id": 305, "display_name": "Key.pdf", "mime_class": "pdf"},
         {"id": 4, "folder_id": 300, "display_name": "secret.docx", "mime_class": "doc", "hidden_for_user": true},
         {"id": 5, "folder_id": 303, "display_name": "data.csv", "mime_class": "text", "locked_for_user": true,
          "lock_info": {"asset_string": "attachment_5", "unlock_at": "2026-12-23T14:00:00Z"}},
         {"id": 6, "folder_id": 300, "filename": "Notes 2.txt", "display_name": "", "mime_class": "text"}]
        """

    static func canvas(_ replies: [String: FakeCanvas.Reply]) -> FakeCanvas {
        FakeCanvas { request in replies[request.url!.path()] ?? .init(status: 404, body: #"{"errors":[{"message":"not found"}]}"#) }
    }

    static let normal: [String: FakeCanvas.Reply] = [
        modules: .init(body: modulesJSON),
        moreItems: .init(body: moreItemsJSON),
        pages: .init(body: pagesJSON),
        pages + "/start-here": .init(body: pageJSON),
        pages + "/caf%C3%A9%20notes": .init(body: lockedPageJSON),
        folders: .init(body: foldersJSON),
        files: .init(body: filesJSON)
    ]

    static let refused = FakeCanvas.Reply(status: 403, body: #"{"status":"unauthorized","errors":[{"message":"user not authorized to perform that action"}]}"#)
}

private let now = try! Date("2026-12-20T12:00:00Z", strategy: .iso8601)
private func date(_ text: String) -> Date { try! Date(text, strategy: .iso8601) }

@Suite("Modules, pages and files")
struct CourseContentTests {
    @Test("Modules come in order, with their items in order and your progress")
    func modules() async throws {
        let canvas = ContentFixture.canvas(ContentFixture.normal)
        let modules = try await canvas.client().modules(courseID: 401, now: now)
        let base = canvas.baseURL.absoluteString

        let query = canvas.requests.first?.url?.query() ?? ""
        #expect(query.contains("include%5B%5D=items") && query.contains("include%5B%5D=content_details"))
        // The one that can't be read is left out; the rest are in Canvas's order.
        #expect(modules.map(\.name) == ["Week 1", "Week 2", "Week 3", "Final review", "Readings"])
        #expect(modules.map(\.state) == [.completed, .started, .locked, .locked, .unlocked])
        #expect(modules[0].url.absoluteString == "\(base)/courses/401/modules#module_1")
        #expect(modules[1].inOrder && !modules[0].inOrder)

        let week1 = modules[0]
        #expect(week1.items.map(\.title) == ["Before class", "Cells on the web", "Cell quiz", "Bad link", "Untitled"])
        #expect(week1.items.map(\.kind) == [.header, .link, .quiz, .link, .tool])
        // A link goes straight to its site, and one that would run code goes nowhere.
        #expect(week1.items[1].url?.absoluteString == "https://example.org/cells")
        #expect(week1.items[3].url == nil)
        #expect(week1.items[4].url?.absoluteString == "\(base)/courses/401/modules/items/15")
        #expect(week1.items[2].requirement == CompletionRequirement(kind: .minPercentage(80), isDone: true))
        #expect(week1.progress == (2, 2))

        let week2 = modules[1]
        #expect(week2.items.map(\.kind) == [.page(url: "enzyme-notes"), .assignment(id: 52), .discussion, .quiz, .file, .other])
        #expect(week2.items.map(\.indent) == [0, 0, 1, 5, 0, 0])
        #expect(week2.items[1].dueAt == date("2026-12-22T04:59:00Z"))
        #expect(week2.items[1].pointsPossible == 20)
        #expect(week2.items.map { $0.requirement?.kind } == [.view, .submit, .contribute, .minScore(8), nil, .markDone])
        #expect(week2.progress == (1, 5))
    }

    @Test("Locked modules and items say when they unlock")
    func locks() async throws {
        let modules = try await ContentFixture.canvas(ContentFixture.normal).client().modules(courseID: 401, now: now)
        let week1 = modules[0], week2 = modules[1], week3 = modules[2], review = modules[3]

        // Items that are open have no lock.
        #expect(week2.items[0].lock == nil && week2.items[1].lock == nil && modules[0].lock == nil)
        // Waiting for the items before it in an in-order module, but not in one you can do in any order.
        #expect(week2.items[2].lock == ContentLock(afterPreviousItems: true))
        #expect(week1.items[4].lock == ContentLock(unlockAt: date("2026-12-23T14:00:00Z")))
        // Opens on a date, or closed on one.
        #expect(week2.items[3].lock == ContentLock(unlockAt: date("2026-12-23T14:00:00Z")))
        #expect(week2.items[4].lock == ContentLock(closedAt: date("2026-12-01T05:00:00Z")))

        // A locked module opens on its date and after the modules it waits for; its items say the same.
        let week3Lock = ContentLock(unlockAt: date("2026-12-28T05:00:00Z"), prerequisites: ["Week 2"])
        #expect(week3.lock == week3Lock)
        #expect(week3.items[0].lock == week3Lock)
        // A date that's passed isn't the reason; a module you've completed (Week 1) or that no
        // longer exists is left out.
        #expect(review.lock == ContentLock(prerequisites: ["Week 3"]))
        #expect(review.items[0].lock == ContentLock(prerequisites: ["Week 3"]))
    }

    @Test("A lock as it stands now: only an opening date still to come, and a closing date that's passed")
    func lockAsOf() {
        let before = date("2026-12-01T05:00:00Z"), after = date("2027-01-05T05:00:00Z")
        let lock = ContentLock(unlockAt: before, prerequisites: ["Week 2"], module: "Labs", closedAt: after)
        #expect(lock.asOf(now) == ContentLock(prerequisites: ["Week 2"], module: "Labs"))
        #expect(ContentLock(unlockAt: after, closedAt: before).asOf(now) == ContentLock(unlockAt: after, closedAt: before))
    }

    @Test("A module with too many items to come inline gets them on their own")
    func moreItems() async throws {
        let canvas = ContentFixture.canvas(ContentFixture.normal)
        let modules = try await canvas.client().modules(courseID: 401, now: now)
        #expect(modules[4].items.map(\.title) == ["Chapter 8", "Chapter 9"])
        let request = try #require(canvas.requests.first { $0.url?.path() == ContentFixture.moreItems })
        #expect(request.url?.query()?.contains("include%5B%5D=content_details") == true)
        // Only for that module.
        #expect(canvas.requests.count == 2)
    }

    @Test("Pages list the front page first, then by title, with locks")
    func pages() async throws {
        let canvas = ContentFixture.canvas(ContentFixture.normal)
        let pages = try await canvas.client().pages(courseID: 401)
        #expect(canvas.requests.first?.url?.query()?.contains("sort=title") == true)
        #expect(pages.map(\.title) == ["Start here", "Week 2 notes", "Week 10 notes"])
        #expect(pages[0].isFrontPage)
        #expect(pages[0].updatedAt == nil)
        #expect(pages[2].updatedAt == date("2026-12-10T15:00:00Z"))
        #expect(pages[1].lock == ContentLock(module: "Week 3"))
        #expect(pages[0].lock == nil)
        #expect(pages[0].htmlURL.absoluteString == "\(canvas.baseURL.absoluteString)/courses/401/pages/start-here")
    }

    @Test("A page opens with its text, shown safely")
    func page() async throws {
        let canvas = ContentFixture.canvas(ContentFixture.normal)
        let page = try await canvas.client().page(courseID: 401, url: "start-here")
        #expect(page.summary.title == "Start here")
        #expect(outline(page.body) == [
            "## Welcome",
            "Read the [notes](\(canvas.baseURL.absoluteString)/courses/401/pages/week-2-notes)."
        ])
    }

    @Test("A locked page has no text, and says when it unlocks; odd names are escaped in the address")
    func lockedPage() async throws {
        let canvas = ContentFixture.canvas(ContentFixture.normal)
        let page = try await canvas.client().page(courseID: 401, url: "café notes")
        #expect(canvas.requests.first?.url?.path() == "/api/v1/courses/401/pages/caf%C3%A9%20notes")
        #expect(page.body.isEmpty)
        #expect(page.summary.lock == ContentLock(unlockAt: date("2026-12-23T14:00:00Z")))
    }

    @Test("Files: folders in a tree, without hidden ones, and every file opens in Canvas")
    func files() async throws {
        let canvas = ContentFixture.canvas(ContentFixture.normal)
        let files = try await canvas.client().files(courseID: 401)
        let base = canvas.baseURL.absoluteString

        #expect(files.rootID == 300)
        #expect(files.subfolders(of: 300).map(\.name) == ["Exams", "Lectures", "Old quizzes"])
        #expect(files.subfolders(of: 301).map(\.name) == ["Week 2", "Week 10"])
        #expect(files.folders[304] == nil && files.folders[305] == nil)
        #expect(files.folders[306]?.lock == ContentLock(unlockAt: date("2027-01-05T14:00:00Z")))
        // Canvas sends both dates for a folder that opened and has closed again: it's closed, not
        // waiting to open on a date that's passed.
        let closed = try #require(files.folders[307]?.lock)
        #expect(closed.asOf(now) == ContentLock(closedAt: date("2026-12-15T05:00:00Z")))
        #expect(files.folders[306]?.lock?.asOf(now) == files.folders[306]?.lock)
        #expect(files.path(to: 302).map(\.name) == ["Lectures", "Week 10"])
        #expect(files.path(to: 300).isEmpty)
        #expect(files.count(in: 301) == 2)

        // Hidden files and files in hidden folders are left out; the rest are by name.
        #expect(files.files.map(\.name) == ["data.csv", "Lecture 10.pptx", "Notes 2.txt", "syllabus.pdf"])
        #expect(files.files(in: 300).map(\.name) == ["Notes 2.txt", "syllabus.pdf"])
        #expect(files.files.map(\.kind) == [.spreadsheet, .presentation, .document, .pdf])
        let syllabus = try #require(files.files.last)
        #expect(syllabus.size == 120000)
        #expect(syllabus.updatedAt == date("2026-08-20T15:00:00Z"))
        // Canvas's page for the file, not the download link with its verifier.
        #expect(syllabus.url.absoluteString == "\(base)/courses/401/files/1")
        #expect(files.files[0].lock == ContentLock(unlockAt: date("2026-12-23T14:00:00Z")))
    }
}

@Suite("Course page: modules, pages and files")
@MainActor
struct CoursePageContentTests {
    @Test("Each part loads when first opened, and is kept")
    func keepsForTheSession() async throws {
        let canvas = ContentFixture.canvas(ContentFixture.normal)
        let page = CoursePage(courseID: 401, courseName: "BIO 201", client: try canvas.client())
        func count(_ path: String) -> Int { canvas.requests.count { $0.url?.path() == path } }

        await page.openModules()
        await page.openModules()
        #expect(page.modules.value?.count == 5)
        #expect(count(ContentFixture.modules) == 1)

        await page.openPages()
        await page.openPages()
        #expect(page.pages.value?.count == 3)
        #expect(count(ContentFixture.pages) == 1)

        await page.openWikiPage("start-here")
        await page.openWikiPage("start-here")
        #expect(page.wikiPage("start-here").value?.summary.title == "Start here")
        #expect(page.wikiPage("week-2-notes").value == nil)
        #expect(count(ContentFixture.pages + "/start-here") == 1)
        await page.loadWikiPage("start-here")
        #expect(count(ContentFixture.pages + "/start-here") == 2)

        await page.openFiles()
        await page.openFiles()
        #expect(page.files.value?.files.count == 4)
        #expect(count(ContentFixture.files) == 1)
    }

    @Test("Pages and files Canvas won't list are unavailable, but a page still opens on its own")
    func refused() async throws {
        var replies = ContentFixture.normal
        // Canvas answers 404 for the list of pages when the Pages section is off, and refuses
        // the files when Files is off, though the folders still come.
        replies[ContentFixture.pages] = .init(status: 404, body: #"{"message":"That page has been disabled for this course"}"#)
        replies[ContentFixture.files] = ContentFixture.refused
        let page = CoursePage(courseID: 401, courseName: "BIO 201", client: try ContentFixture.canvas(replies).client())

        await page.openPages()
        #expect(page.pages.isUnavailable && page.pages.error == nil)
        await page.openWikiPage("start-here")
        #expect(page.wikiPage("start-here").value != nil)
        await page.openFiles()
        #expect(page.files.isUnavailable && page.files.error == nil)
        #expect(!page.isUnauthorized)
    }

    @Test("A rejected token on a page counts as the course's")
    func rejected() async throws {
        var replies = ContentFixture.normal
        replies[ContentFixture.pages + "/start-here"] = .init(
            status: 401,
            headers: ["Content-Type": "application/json", "WWW-Authenticate": #"Bearer realm="canvas-lms""#],
            body: #"{"errors":[{"message":"Invalid access token."}]}"#
        )
        let page = CoursePage(courseID: 401, courseName: "BIO 201", client: try ContentFixture.canvas(replies).client())
        await page.openWikiPage("start-here")
        #expect(page.wikiPage("start-here").error?.isUnauthorized == true)
        #expect(page.isUnauthorized)
    }
}
