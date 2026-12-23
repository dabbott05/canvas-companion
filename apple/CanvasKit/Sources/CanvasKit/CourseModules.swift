import Foundation

// What the Modules page shows: the course's modules in order, each with its items, your
// progress, what each item asks you to do, and why anything locked is locked.

/// Why you can't open something yet, as far as Canvas says. More than one can apply: a module
/// can open on a date and also wait for another module.
public struct ContentLock: Sendable, Equatable {
    /// It opens on this date.
    public var unlockAt: Date?
    /// It opens once you've completed these modules.
    public var prerequisites: [String] = []
    /// It opens once you've completed the items before it in its module.
    public var afterPreviousItems = false
    /// It's in this module, which isn't open to you yet. Only when there's no more precise reason.
    public var module: String?
    /// It closed on this date.
    public var closedAt: Date?

    public init(unlockAt: Date? = nil, prerequisites: [String] = [], afterPreviousItems: Bool = false, module: String? = nil, closedAt: Date? = nil) {
        self.unlockAt = unlockAt
        self.prerequisites = prerequisites
        self.afterPreviousItems = afterPreviousItems
        self.module = module
        self.closedAt = closedAt
    }

    /// The lock as it stands at `now`: an opening date that's passed, or a closing date still to
    /// come, isn't why it's locked. Canvas can send both dates for a folder that has closed.
    public func asOf(_ now: Date) -> ContentLock {
        var lock = self
        lock.unlockAt = unlockAt.flatMap { $0 > now ? $0 : nil }
        lock.closedAt = closedAt.flatMap { $0 <= now ? $0 : nil }
        return lock
    }
}

public struct CourseModule: Sendable, Equatable, Identifiable {
    /// Your progress through it.
    public enum State: Sendable, Equatable {
        case locked, unlocked, started, completed
    }

    public var id: Int
    public var name: String
    /// nil when Canvas doesn't say, as for a teacher.
    public var state: State?
    /// Why it's locked, while it is.
    public var lock: ContentLock?
    /// The items must be completed in order.
    public var inOrder: Bool
    /// Completing any one item completes the module, instead of all of them.
    public var completeOne: Bool
    public var items: [ModuleItem]
    public var url: URL

    /// How many items ask something of you, and how many of those you've done.
    public var progress: (done: Int, total: Int) {
        let required = items.compactMap(\.requirement)
        return (required.count(where: \.isDone), required.count)
    }
}

public struct ModuleItem: Sendable, Equatable, Identifiable {
    public enum Kind: Sendable, Equatable {
        /// Opens on the app's assignment page.
        case assignment(id: Int)
        /// Opens on the app's page for it.
        case page(url: String)
        case quiz, discussion, file
        /// A link to another site.
        case link
        /// A tool the school added to Canvas.
        case tool
        /// A heading between items, not something to open.
        case header
        case other
    }

    public var id: Int
    public var title: String
    public var kind: Kind
    /// How far it's indented under the items above it, from 0.
    public var indent: Int
    /// Where it opens outside the app: the site for a link, otherwise the item in Canvas.
    public var url: URL?
    public var dueAt: Date?
    public var pointsPossible: Double?
    /// What you have to do to complete it, if anything.
    public var requirement: CompletionRequirement?
    /// Why you can't open it yet, while you can't.
    public var lock: ContentLock?
}

/// What a module asks you to do with one of its items.
public struct CompletionRequirement: Sendable, Equatable {
    public enum Kind: Sendable, Equatable {
        case view, submit, contribute, markDone
        case minScore(Double)
        case minPercentage(Double)
        case other
    }

    public var kind: Kind
    /// You've done it.
    public var isDone: Bool
}

extension CanvasClient {
    /// The course's modules in order, each with its items and your progress.
    public func modules(courseID: Int, now: Date = .now) async throws(CanvasError) -> [CourseModule] {
        let path = "/api/v1/courses/\(courseID)/modules"
        let found: [Lenient<RawModule>] = try await getAll(path, query: repeated("include[]", ["items", "content_details"]))
        var modules = found.compactMap(\.value)
        // Canvas leaves out the items of a module with more than 100. Those load on their own.
        for index in modules.indices where modules[index].items == nil && (modules[index].itemsCount ?? 0) > 0 {
            modules[index].items = try await getAll(
                "\(path)/\(modules[index].id)/items",
                query: repeated("include[]", ["content_details"])
            )
        }
        return CourseModule.list(modules, courseID: courseID, baseURL: baseURL, now: now)
    }
}

extension CourseModule {
    static func list(_ raw: [RawModule], courseID: Int, baseURL: URL, now: Date) -> [CourseModule] {
        let names = Dictionary(raw.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
        let completed = Set(raw.filter { $0.state == "completed" }.map(\.id))
        return raw
            .sorted { ($0.position ?? .max, $0.id) < ($1.position ?? .max, $1.id) }
            .map { CourseModule($0, names: names, completed: completed, courseID: courseID, baseURL: baseURL, now: now) }
    }

    init(_ raw: RawModule, names: [Int: String], completed: Set<Int>, courseID: Int, baseURL: URL, now: Date) {
        id = raw.id
        name = raw.name
        state = switch raw.state {
        case "locked": .locked
        case "unlocked": .unlocked
        case "started": .started
        case "completed": .completed
        default: nil
        }
        inOrder = raw.requireSequentialProgress == true
        completeOne = raw.requirementType == "one"
        var link = URLComponents(url: baseURL.appending(path: "courses/\(courseID)/modules"), resolvingAgainstBaseURL: true)
        link?.fragment = "module_\(raw.id)"
        url = link?.url ?? baseURL
        if state == .locked {
            let unlockAt = parseCanvasDate(raw.unlockAt).flatMap { $0 > now ? $0 : nil }
            // Only the modules still to complete: the ones you've done aren't holding it back.
            let waitingFor = (raw.prerequisiteModuleIds ?? []).filter { !completed.contains($0) }
            lock = ContentLock(unlockAt: unlockAt, prerequisites: waitingFor.compactMap { names[$0] })
        } else {
            lock = nil
        }
        items = []
        let module = self
        items = (raw.items ?? []).compactMap(\.value)
            .sorted { ($0.position ?? .max, $0.id) < ($1.position ?? .max, $1.id) }
            .map { ModuleItem($0, in: module, names: names, baseURL: baseURL) }
    }
}

extension ModuleItem {
    init(_ raw: RawModuleItem, in module: CourseModule, names: [Int: String], baseURL: URL) {
        id = raw.id
        title = raw.title.flatMap { $0.isEmpty ? nil : $0 } ?? "Untitled"
        kind = switch raw.type {
        case "Assignment": raw.contentId.map { .assignment(id: $0) } ?? .other
        case "Page": raw.pageUrl.map { .page(url: $0) } ?? .other
        case "Quiz": .quiz
        case "Discussion": .discussion
        case "File": .file
        case "ExternalUrl": .link
        case "ExternalTool": .tool
        case "SubHeader": .header
        default: .other
        }
        indent = max(0, min(raw.indent ?? 0, 5))
        // A link goes straight to its site; everything else opens in Canvas, in its module.
        url = kind == .link ? canvasLink(raw.externalUrl, on: baseURL) : canvasLink(raw.htmlUrl, on: baseURL)
        let details = raw.contentDetails?.value
        dueAt = parseCanvasDate(details?.dueAt)
        pointsPossible = details?.pointsPossible
        requirement = raw.completionRequirement?.value.map(CompletionRequirement.init)
        lock = ModuleItem.lock(details, in: module, names: names)
    }

    /// Why the item is locked. Its module's own lock comes first, since nothing in a locked
    /// module opens. Otherwise Canvas says why: a date, its module's order, or a date it closed.
    private static func lock(_ details: RawModuleItem.Details?, in module: CourseModule, names: [Int: String]) -> ContentLock? {
        if let lock = module.lock { return lock }
        guard details?.lockedForUser == true else { return nil }
        let info = details?.lockInfo?.value
        var lock = ContentLock(unlockAt: parseCanvasDate(info?.unlockAt), closedAt: parseCanvasDate(info?.lockAt))
        if let waiting = info?.contextModule?.value {
            if waiting.id == nil || waiting.id == module.id {
                // Its own module is open, so it's waiting for the items before it.
                lock.afterPreviousItems = module.inOrder
            } else {
                // It's also in another module, which isn't open yet.
                lock.module = waiting.name ?? waiting.id.flatMap { names[$0] }
            }
        }
        return lock
    }
}

extension CompletionRequirement {
    init(_ raw: RawModuleItem.Requirement) {
        kind = switch raw.type {
        case "must_view": .view
        case "must_submit": .submit
        case "must_contribute": .contribute
        case "must_mark_done": .markDone
        case "min_score": raw.minScore.map { .minScore($0) } ?? .other
        case "min_percentage": raw.minPercentage.map { .minPercentage($0) } ?? .other
        default: .other
        }
        isDone = raw.completed == true
    }
}
