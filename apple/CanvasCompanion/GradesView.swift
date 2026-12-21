import CanvasKit
import SwiftUI

/// A course's grades, like Canvas's Grades page: the total Canvas shows, each assignment group's
/// total and weight, what the drop rules left out, the letter scale, and every assignment's
/// score, with the class statistics when you ask for them.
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
        ) { course, _, work in
            TimelineView(.periodic(from: .now, by: 60)) { context in
                GradesContent(courseID: course.id, work: work, now: context.date, showStatistics: showStatistics)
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
    let work: CourseWork
    let now: Date
    let showStatistics: Bool

    @State private var width: CGFloat = 0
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
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
        }
    }

    // MARK: Group totals

    private var groupTotals: some View {
        Panel(title: "Assignment groups", subtitle: work.weighted ? "Weighted" : nil) {
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 12, verticalSpacing: 10) {
                ForEach(work.groups) { group in
                    let result = work.total(for: group.id)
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
        ForEach(work.groups) { group in
            Panel(title: group.name, subtitle: groupSubtitle(group)) {
                if group.assignments.isEmpty {
                    EmptyText("No assignments in this group.")
                } else {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(group.assignments) { assignment in
                            AssignmentRow(
                                courseID: courseID,
                                assignment: assignment,
                                now: now,
                                dropped: work.grade.dropped.contains(assignment.id),
                                showStatistics: showStatistics
                            )
                        }
                    }
                }
            }
        }
    }

    /// "85% · 17/20 pts".
    private func groupSubtitle(_ group: AssignmentGroup) -> String? {
        guard let result = work.total(for: group.id), let percent = result.percent else { return nil }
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
