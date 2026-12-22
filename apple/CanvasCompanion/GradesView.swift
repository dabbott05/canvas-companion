import CanvasKit
import SwiftUI

/// A course's grades, like Canvas's Grades page: the total Canvas shows, each assignment group's
/// total and weight, what the drop rules left out, the letter scale, and every assignment's
/// score, with the class statistics when you ask for them. What-if scores and "What do I need?"
/// are in WhatIfView.
struct GradesView: View {
    let courseID: Int

    @AppStorage("showClassStatistics") private var showStatistics = false

    var body: some View {
        CourseSubpage(
            courseID: courseID,
            title: "Grades",
            part: \.work,
            isLoading: \.isLoadingWork,
            open: { await $0.openWork($1) },
            refresh: { await $0.refreshWork($1) },
            canvasURL: { $0.url.appending(path: "grades") }
        ) { course, page, work in
            TimelineView(.periodic(from: .now, by: 60)) { context in
                GradesContent(courseID: course.id, page: page, work: work, now: context.date, showStatistics: showStatistics)
            }
        }
        .toolbar {
            ToolbarItem(placement: .secondaryAction) {
                Toggle("Class statistics", systemImage: "chart.bar.xaxis", isOn: $showStatistics)
            }
        }
    }
}

private struct GradesContent: View {
    let courseID: Int
    let page: CoursePage
    let work: CourseWork
    let now: Date
    let showStatistics: Bool

    @State private var width: CGFloat = 0
    @State private var showsNeed = false
    @Environment(\.dynamicTypeSize) private var typeSize

    /// The summary goes beside the assignments on iPad and Mac, as in Canvas.
    private var isWide: Bool { width >= 760 && !typeSize.isAccessibilitySize }

    var body: some View {
        Group {
            if isWide {
                HStack(alignment: .top, spacing: 16) {
                    VStack(spacing: 16) { groupLists }
                    VStack(spacing: 16) { total; groupTotals; scale }.frame(width: 320)
                }
            } else {
                VStack(spacing: 16) {
                    total
                    groupTotals
                    groupLists
                    scale
                }
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .sheet(isPresented: $showsNeed) { GradeNeedSheet(work: work, page: page) }
    }

    /// What-if mode. Off when the instructor hides the total, since it would show one.
    private var isWhatIf: Bool { page.showsWhatIf && !work.totalHidden }

    /// The grade the page shows: Canvas's, or with your what-if scores.
    private var shown: CourseGrade {
        isWhatIf ? work.book.applying(page.whatIfScores).grade() : work.grade
    }

    private func total(for groupID: Int, in grade: CourseGrade) -> CourseGrade.Group? {
        grade.groups.first { $0.id == groupID }
    }

    private var hiddenCount: Int {
        work.assignments.count { $0.submission?.isGradeHidden == true }
    }

    // MARK: Total

    private var total: some View {
        Panel(title: "Total") {
            VStack(alignment: .leading, spacing: 8) {
                if work.totalHidden {
                    Text("Your instructor hides the course total.").foregroundStyle(.secondary)
                } else if let percent = work.canvasPercent {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(Format.score(percent)).font(.largeTitle.weight(.semibold).monospacedDigit())
                        if let letter = work.canvasLetter {
                            Text(letter)
                                .font(.title3.weight(.semibold))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 1)
                                .background(Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 6))
                        }
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("Total: \(Format.score(percent))\(work.canvasLetter.map { ", \($0)" } ?? "")")
                } else {
                    Text("No grades yet").foregroundStyle(.secondary)
                }
                if hiddenCount > 0 {
                    Label(
                        hiddenCount == 1
                            ? "1 grade isn't posted yet, so it isn't counted."
                            : "\(hiddenCount) grades aren't posted yet, so they aren't counted.",
                        systemImage: "eye.slash"
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
                if work.hasGradingPeriods {
                    Text("For all grading periods together.").font(.caption).foregroundStyle(.secondary)
                }
                if !work.totalHidden {
                    if isWhatIf { whatIfTotal }
                    whatIfButtons
                }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
        }
    }

    private var whatIfTotal: some View {
        VStack(alignment: .leading, spacing: 6) {
            Divider()
            let percent = shown.percent
            let letter = percent.flatMap { work.scheme?.letter(for: $0) }
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("What-if").foregroundStyle(.secondary)
                Text(percent.map(Format.percent) ?? "–").font(.title.weight(.semibold).monospacedDigit())
                if let letter {
                    Text(letter)
                        .font(.headline)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 1)
                        .background(Color.accentColor.opacity(0.15), in: RoundedRectangle(cornerRadius: 6))
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("What-if total: \(percent.map(Format.percent) ?? "none")\(letter.map { ", \($0)" } ?? "")")
            let count = page.whatIfScores.count
            Text(count == 0
                ? "Type scores below to see what they'd do. Nothing is saved or sent to Canvas."
                : "With \(count) what-if \(count == 1 ? "score" : "scores"). They stay until you quit the app, and nothing is sent to Canvas.")
                .font(.caption)
                .foregroundStyle(.secondary)
            if let differs = Format.gradeDiffers(work) {
                Label(differs, systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private var whatIfButtons: some View {
        HStack(spacing: 8) {
            if isWhatIf {
                Button("Done", systemImage: "checkmark") { page.showsWhatIf = false }
                Button("Reset", systemImage: "arrow.counterclockwise") { page.whatIfScores = [:] }
                    .disabled(page.whatIfScores.isEmpty)
            } else {
                Button(page.whatIfScores.isEmpty ? "What-if" : "What-if (\(page.whatIfScores.count))", systemImage: "wand.and.stars") {
                    page.showsWhatIf = true
                }
            }
            Button("What do I need?", systemImage: "target") { showsNeed = true }
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .padding(.top, 4)
    }

    // MARK: Group totals

    private var groupTotals: some View {
        Panel(title: "Assignment groups", subtitle: work.weighted ? "Weighted" : nil) {
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 12, verticalSpacing: 10) {
                let grade = shown
                ForEach(work.groups) { group in
                    let result = total(for: group.id, in: grade)
                    GridRow {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(group.name)
                            if let rules = Format.dropRules(group) {
                                Text(rules).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        if work.weighted {
                            Text(Format.percent(group.weight))
                                .font(.callout.monospacedDigit())
                                .foregroundStyle(.secondary)
                                .gridColumnAlignment(.trailing)
                        }
                        VStack(alignment: .trailing, spacing: 1) {
                            Text(result?.percent.map(Format.score) ?? "–").fontWeight(.medium).monospacedDigit()
                            if let result, result.possible > 0 {
                                Text("\(Format.number(result.score))/\(Format.number(result.possible))")
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .gridColumnAlignment(.trailing)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
        }
    }

    // MARK: Assignments by group

    private var groupLists: some View {
        let grade = shown
        return ForEach(work.groups) { group in
            Panel(title: group.name, subtitle: groupSubtitle(group, grade)) {
                if group.assignments.isEmpty {
                    EmptyText("No assignments in this group.")
                } else {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(group.assignments) { assignment in
                            if isWhatIf {
                                WhatIfRow(
                                    assignment: assignment,
                                    dropped: grade.dropped.contains(assignment.id),
                                    score: Binding(
                                        get: { page.whatIfScores[assignment.id] },
                                        set: { page.whatIfScores[assignment.id] = $0 }
                                    )
                                )
                            } else {
                                AssignmentRow(
                                    courseID: courseID,
                                    assignment: assignment,
                                    now: now,
                                    dropped: grade.dropped.contains(assignment.id),
                                    showStatistics: showStatistics
                                )
                            }
                        }
                        if isWhatIf { fillMenu(group) }
                    }
                }
            }
        }
    }

    /// Fills the group's work that isn't graded yet with the same percent.
    @ViewBuilder
    private func fillMenu(_ group: AssignmentGroup) -> some View {
        let open = work.remaining.filter { $0.groupID == group.id }
        if !open.isEmpty {
            Menu("Fill \(open.count == 1 ? "the ungraded one" : "the \(open.count) ungraded") with…", systemImage: "square.and.pencil") {
                ForEach([100.0, 90, 80, 70, 60], id: \.self) { percent in
                    Button(Format.percent(percent)) {
                        for assignment in open {
                            guard let points = assignment.pointsPossible else { continue }
                            page.whatIfScores[assignment.id] = points * percent / 100
                        }
                    }
                }
                Divider()
                Button("Clear", role: .destructive) {
                    for assignment in open { page.whatIfScores[assignment.id] = nil }
                }
            }
            .menuStyle(.button)
            .buttonStyle(.borderless)
            .controlSize(.small)
            .fixedSize()
            .padding(.horizontal, 6)
            .padding(.top, 6)
        }
    }

    /// "85% · 17/20 pts".
    private func groupSubtitle(_ group: AssignmentGroup, _ grade: CourseGrade) -> String? {
        guard let result = total(for: group.id, in: grade), let percent = result.percent else { return nil }
        return "\(Format.score(percent)) · \(Format.number(result.score))/\(Format.number(result.possible)) pts"
    }

    // MARK: Letter scale

    @ViewBuilder
    private var scale: some View {
        if let scheme = work.scheme {
            Panel(title: "Grading scale") {
                Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 16, verticalSpacing: 4) {
                    ForEach(Array(scheme.rows.enumerated()), id: \.offset) { _, row in
                        GridRow {
                            Text(row.name).fontWeight(.medium)
                            Text(row.minimum > 0 ? "from \(Format.percent(row.minimum * 100))" : "below that")
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                        .font(.callout)
                        .accessibilityElement(children: .combine)
                    }
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 4)
            }
        }
    }
}
