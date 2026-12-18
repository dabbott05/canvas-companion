import Foundation
import Testing
@testable import CanvasKit

@Suite("Dashboard filter")
struct DashboardFilterTests {
    /// Courses 1 and 2 are shown by default, 3 isn't. One personal to-do with no course.
    let data = DashboardData(
        userName: "Sam",
        baseURL: URL(string: "https://canvas.example.edu")!,
        fetchedAt: fixtureNow,
        courses: [course(1, dueThisWeek: 1), course(3, shown: false, dueThisWeek: 1), course(2)],
        courseSelection: .starred,
        due: [
            dueItem("one", course: 1, due: isoDate("2026-12-10T12:00:00Z")),
            dueItem("note", kind: .note, course: nil, due: isoDate("2026-12-10T13:00:00Z")),
            dueItem("three", course: 3, due: isoDate("2026-12-11T12:00:00Z"))
        ],
        missing: [
            MissingItem(id: 1, title: "m1", courseID: 1, courseName: "", dueAt: nil, points: nil, url: URL(string: "https://x")!),
            MissingItem(id: 3, title: "m3", courseID: 3, courseName: "", dueAt: nil, points: nil, url: URL(string: "https://x")!)
        ],
        announcements: [
            Announcement(id: 2, title: "a2", courseID: 2, courseName: "", postedAt: nil, author: nil, snippet: "", url: URL(string: "https://x")!),
            Announcement(id: 9, title: "global", courseID: nil, courseName: "", postedAt: nil, author: nil, snippet: "", url: URL(string: "https://x")!)
        ],
        warnings: []
    )

    func filtered(_ filter: DashboardFilter) -> FilteredDashboard {
        data.filtered(by: filter, now: fixtureNow, calendar: chicago)
    }

    @Test("By default, shows the default courses and items with no course")
    func defaults() {
        let view = filtered(DashboardFilter())
        #expect(view.courses.map(\.id) == [1, 2])
        #expect(view.hiddenCourseCount == 1)
        #expect(view.selectedCourse == nil)
        #expect(view.due.map(\.id) == ["one", "note"])
        #expect(view.missing.map(\.id) == [1])
        #expect(view.announcements.map(\.id) == [2, 9])
        #expect(view.dueThisWeek == 1)
    }

    @Test("Card counts are as of now, so an old saved dashboard still adds up to the top stat")
    func countsAsOfNow() {
        var saved = data
        saved.courses = saved.courses.map { var course = $0; course.dueThisWeek = 5; return course } // out of date
        let all = DashboardFilter(showAllCourses: true)

        let today = saved.filtered(by: all, now: fixtureNow, calendar: chicago)
        #expect(today.courses.map(\.dueThisWeek) == [1, 0, 1])
        #expect(today.courses.map(\.dueThisWeek).reduce(0, +) == today.dueThisWeek)

        // Three days later, everything in it was due before today.
        let later = saved.filtered(by: all, now: fixtureNow.addingTimeInterval(3 * 86_400), calendar: chicago)
        #expect(later.courses.map(\.dueThisWeek) == [0, 0, 0])
        #expect(later.dueThisWeek == 0)
    }

    @Test("Coming up on an old saved dashboard leaves out what's finished from earlier days")
    func comingUpOnOldCopy() {
        var saved = data
        saved.due = [
            dueItem("handed in", due: isoDate("2026-12-09T15:00:00Z"), submitted: true),
            dueItem("still open", kind: .quiz, due: isoDate("2026-12-09T20:00:00Z")),
            dueItem("event", kind: .event, due: isoDate("2026-12-10T20:00:00Z")),
            dueItem("handed in today", due: isoDate("2026-12-12T15:00:00Z"), submitted: true),
            dueItem("next week", due: isoDate("2026-12-14T15:00:00Z"))
        ]
        // Three days after it was saved, at noon in Chicago.
        let view = saved.filtered(by: DashboardFilter(), now: isoDate("2026-12-12T18:00:00Z"), calendar: chicago)
        #expect(view.due.map(\.id) == ["still open", "handed in today", "next week"])
        #expect(view.dueThisWeek == 1) // only "next week": "still open" is from an earlier day
    }

    @Test("Show all puts the default courses first, then the rest")
    func showAll() {
        let view = filtered(DashboardFilter(showAllCourses: true))
        #expect(view.courses.map(\.id) == [1, 2, 3])
        #expect(view.due.map(\.id) == ["one", "note", "three"])
        #expect(view.missing.map(\.id) == [1, 3])
        #expect(view.dueThisWeek == 2)
    }

    @Test("Picking a course narrows everything to it, even items with no course")
    func pickCourse() {
        let view = filtered(DashboardFilter(selectedCourseID: 1))
        #expect(view.selectedCourse?.id == 1)
        #expect(view.courses.map(\.id) == [1, 2]) // the cards stay
        #expect(view.due.map(\.id) == ["one"])
        #expect(view.announcements.isEmpty)
        #expect(view.dueThisWeek == 1)
    }

    @Test("A picked course that isn't on screen is ignored")
    func pickHiddenCourse() {
        let view = filtered(DashboardFilter(selectedCourseID: 3))
        #expect(view.selectedCourse == nil)
        #expect(view.due.map(\.id) == ["one", "note"])
    }

    @Test("The course cards add up to the top stat", arguments: [false, true])
    func cardsAddUp(showAll: Bool) {
        let view = filtered(DashboardFilter(showAllCourses: showAll))
        #expect(view.dueThisWeek == view.courses.reduce(0) { $0 + $1.dueThisWeek })
    }
}
