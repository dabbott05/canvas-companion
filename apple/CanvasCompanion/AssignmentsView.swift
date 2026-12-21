import CanvasKit
import SwiftUI

/// A course's assignments, like Canvas's Assignments page: by date (overdue, upcoming, undated,
/// past) or by assignment group, with a search. Each one opens its own page.
struct AssignmentsView: View {
    let courseID: Int

    /// Canvas's "Show by date" and "Show by type".
    enum Arrangement: String, CaseIterable, Identifiable {
        case byDate, byGroup
        var id: Self { self }
        var label: String { self == .byDate ? "By date" : "By group" }
    }

    @AppStorage("assignmentsArrangement") private var arrangement = Arrangement.byDate
    @State private var query = ""

    var body: some View {
        CourseSubpage(
            courseID: courseID,
            title: "Assignments",
            part: \.work,
            isLoading: \.isLoadingWork,
            open: { await $0.openWork($1) },
            refresh: { await $0.refreshWork($1) },
            canvasURL: { $0.url.appending(path: "assignments") }
        ) { course, _, work in
            // Moves work from Upcoming to Overdue as time passes.
            TimelineView(.periodic(from: .now, by: 60)) { context in
                AssignmentList(courseID: course.id, work: work, now: context.date, arrangement: arrangement, query: query)
            }
        }
        .searchable(text: $query, prompt: "Search assignments")
        .toolbar {
            ToolbarItem(placement: .secondaryAction) {
                Picker("Arrange", selection: $arrangement) {
                    ForEach(Arrangement.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
            }
        }
    }
}

private struct AssignmentList: View {
    let courseID: Int
    let work: CourseWork
    let now: Date
    let arrangement: AssignmentsView.Arrangement
    let query: String

    private var matches: (CourseAssignment) -> Bool {
        let words = query.split(separator: " ").map(String.init)
        return { assignment in words.allSatisfy { assignment.name.localizedStandardContains($0) } }
    }

    var body: some View {
        let sections = self.sections
        if work.assignments.isEmpty {
            EmptyText("This course has no assignments yet.")
        } else if sections.isEmpty {
            EmptyText("No assignments match \u{201C}\(query)\u{201D}.")
        } else {
            VStack(alignment: .leading, spacing: 16) {
                ForEach(sections, id: \.title) { section in
                    Panel(title: section.title, subtitle: section.subtitle) {
                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(section.assignments) { assignment in
                                AssignmentRow(courseID: courseID, assignment: assignment, now: now)
                            }
                        }
                    }
                }
            }
        }
    }

    private struct Section {
        let title: String
        let subtitle: String?
        let assignments: [CourseAssignment]
    }

    private var sections: [Section] {
        switch arrangement {
        case .byDate:
            return work.byDate(now: now).compactMap { dated in
                let assignments = dated.assignments.filter(matches)
                guard !assignments.isEmpty else { return nil }
                return Section(title: dated.section.title, subtitle: nil, assignments: assignments)
            }
        case .byGroup:
            return work.groups.compactMap { group in
                let assignments = group.assignments.filter(matches)
                // Empty groups still show when nothing's being searched, as in Canvas.
                guard !assignments.isEmpty || query.isEmpty else { return nil }
                return Section(title: group.name, subtitle: subtitle(group), assignments: assignments)
            }
        }
    }

    /// "40% of the grade · Drops the lowest score".
    private func subtitle(_ group: AssignmentGroup) -> String? {
        let parts = [work.weighted ? "\(Format.percent(group.weight)) of the grade" : nil, Format.dropRules(group)]
        let text = parts.compactMap { $0 }.joined(separator: " · ")
        return text.isEmpty ? nil : text
    }
}

extension DateSection {
    var title: String {
        switch self {
        case .overdue: "Overdue"
        case .upcoming: "Upcoming"
        case .undated: "No due date"
        case .past: "Past"
        }
    }
}

extension Format {
    /// "Drops the lowest score", "Drops the 2 lowest and the highest scores", or nil.
    static func dropRules(_ group: AssignmentGroup) -> String? {
        func count(_ n: Int, _ word: String) -> String? {
            n == 0 ? nil : n == 1 ? "the \(word)" : "the \(n) \(word)"
        }
        let rules = [count(group.dropLowest, "lowest"), count(group.dropHighest, "highest")].compactMap { $0 }
        guard !rules.isEmpty else { return nil }
        let plural = group.dropLowest + group.dropHighest > 1
        return "Drops \(rules.joined(separator: " and ")) \(plural ? "scores" : "score")"
    }
}
