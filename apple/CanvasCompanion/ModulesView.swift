import CanvasKit
import SwiftUI

/// A course's modules, like Canvas's Modules page: each module's items in order, what each asks
/// you to do, your progress, and when anything locked unlocks. Assignments and pages open in
/// the app; everything else opens in Canvas or on its own site.
struct ModulesView: View {
    let courseID: Int

    var body: some View {
        CourseSubpage(
            courseID: courseID,
            title: "Modules",
            part: \.modules,
            isLoading: \.isLoadingModules,
            open: { await $0.openModules($1) },
            refresh: { await $0.refreshModules($1) },
            canvasURL: { $0.url.appending(path: "modules") }
        ) { course, _, modules in
            TimelineView(.periodic(from: .now, by: 60)) { context in
                if modules.isEmpty {
                    EmptyText("This course has no modules.")
                } else {
                    VStack(alignment: .leading, spacing: 16) {
                        ForEach(modules) { module in
                            ModulePanel(courseID: course.id, module: module, now: context.date)
                        }
                    }
                }
            }
        }
    }
}

private struct ModulePanel: View {
    let courseID: Int
    let module: CourseModule
    let now: Date

    var body: some View {
        Panel(title: module.name, subtitle: subtitle) {
            VStack(alignment: .leading, spacing: 0) {
                if module.lock != nil || rule != nil {
                    VStack(alignment: .leading, spacing: 2) {
                        if let lock = module.lock { LockLine(lock: lock, now: now) }
                        if let rule { Text(rule).font(.caption).foregroundStyle(.secondary) }
                    }
                    .padding(.horizontal, 6)
                    .padding(.bottom, 4)
                }
                if module.items.isEmpty {
                    EmptyText("This module is empty.")
                } else {
                    ForEach(module.items) { item in
                        ModuleItemRow(courseID: courseID, item: item, moduleLock: module.lock, now: now)
                            .padding(.leading, CGFloat(item.indent) * 20)
                    }
                }
            }
        }
    }

    /// Where you are in it: "In progress · 1 of 5 done".
    private var subtitle: String? {
        let state: String? = switch module.state {
        case .completed: "Completed"
        case .started: "In progress"
        case .locked: "Locked"
        case .unlocked, nil: nil
        }
        let (done, total) = module.progress
        let progress = total > 0 && module.state != .completed ? "\(done) of \(total) done" : nil
        let parts = [state, progress].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// How the module is completed, when that's not simply doing everything it asks.
    private var rule: String? {
        guard module.progress.total > 0 else { return nil }
        if module.completeOne { return "Complete any one item" }
        if module.inOrder { return "Complete the items in order" }
        return nil
    }
}

private struct ModuleItemRow: View {
    let courseID: Int
    let item: ModuleItem
    /// The module's own lock, which the module already shows, so its items don't repeat it.
    let moduleLock: ContentLock?
    let now: Date

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        switch item.kind {
        case .header:
            Text(item.title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 6)
                .padding(.top, 10)
                .padding(.bottom, 2)
                .accessibilityAddTraits(.isHeader)
        case .assignment(let id):
            NavigationRow(route: .assignment(courseID: courseID, assignmentID: id)) { label(opensInBrowser: false) }
        case .page(let url):
            NavigationRow(route: .page(courseID: courseID, url: url)) { label(opensInBrowser: false) }
        default:
            LinkRow(url: item.url, hint: "Opens in your browser") { label(opensInBrowser: item.url != nil) }
        }
    }

    private func label(opensInBrowser: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            if !typeSize.isAccessibilitySize {
                Image(systemName: item.lock != nil ? "lock" : item.kind.systemImage)
                    .foregroundStyle(.secondary)
                    .frame(width: 20)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(item.title)
                    .fontWeight(.medium)
                    .foregroundStyle(item.lock != nil ? .secondary : .primary)
                    .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                if let meta {
                    Text(meta).font(.caption).foregroundStyle(.secondary)
                }
                if let lock = item.lock, lock != moduleLock {
                    LockLine(lock: lock, now: now)
                }
                if let requirement = item.requirement {
                    Chip(requirement.label, tone: requirement.isDone ? .ok : .muted)
                }
            }
            Spacer(minLength: 8)
            if opensInBrowser, !typeSize.isAccessibilitySize {
                Image(systemName: "arrow.up.right").font(.caption).foregroundStyle(.tertiary).accessibilityHidden(true)
            }
        }
        .accessibilityElement(children: .combine)
        // Locked with its module, which says why; the row only shows it with a dimmed title.
        .accessibilityValue(item.lock != nil && item.lock == moduleLock ? "Locked" : "")
    }

    /// "Due Dec 22 at 11:59 PM · 20 pts", for work with a due date or points.
    private var meta: String? {
        let parts = [item.dueAt.map { Format.due($0, now: now) }, item.pointsPossible.flatMap(Format.points)].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

extension ModuleItem.Kind {
    var systemImage: String {
        switch self {
        case .assignment: "pencil.and.list.clipboard"
        case .page: "doc.text"
        case .quiz: "checklist"
        case .discussion: "bubble.left.and.bubble.right"
        case .file: "doc"
        case .link: "link"
        case .tool: "puzzlepiece.extension"
        case .header, .other: "square.dashed"
        }
    }
}

extension CompletionRequirement {
    /// What it asks, or that you've done it: "Submit", "Submitted", "Score at least 8".
    var label: String {
        switch kind {
        case .view: isDone ? "Viewed" : "View"
        case .submit: isDone ? "Submitted" : "Submit"
        case .contribute: isDone ? "Contributed" : "Contribute"
        case .markDone: isDone ? "Marked done" : "Mark as done"
        case .minScore(let score): isDone ? "Scored at least \(Format.number(score))" : "Score at least \(Format.number(score))"
        case .minPercentage(let percent): isDone ? "Scored at least \(Format.number(percent))%" : "Score at least \(Format.number(percent))%"
        case .other: isDone ? "Done" : "To do"
        }
    }
}
