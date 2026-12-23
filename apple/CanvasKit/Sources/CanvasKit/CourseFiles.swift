import Foundation

// What the Files page shows: the course's folders and files, as Canvas lets you see them.
// Files open in Canvas, in the browser, so no download link or token leaves the app.

/// The course's folders and files, loaded at once so moving between folders needs no waiting.
public struct CourseFiles: Sendable, Equatable {
    /// The course's top folder. nil if Canvas didn't send one.
    public var rootID: Int?
    public var folders: [Int: CourseFolder]
    /// Every file you can see, by name.
    public var files: [CourseFile]

    /// A folder's subfolders, by name.
    public func subfolders(of folderID: Int?) -> [CourseFolder] {
        folders.values
            .filter { $0.parentID == folderID && $0.id != folderID }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// The files in a folder, by name.
    public func files(in folderID: Int?) -> [CourseFile] {
        files.filter { $0.folderID == folderID }
    }

    /// The folders from the top down to this one, without the top folder.
    public func path(to folderID: Int?) -> [CourseFolder] {
        var path: [CourseFolder] = []
        var next = folderID
        while let id = next, id != rootID, let folder = folders[id], !path.contains(where: { $0.id == id }) {
            path.insert(folder, at: 0)
            next = folder.parentID
        }
        return path
    }

    /// How many folders and files are in a folder.
    public func count(in folderID: Int) -> Int {
        subfolders(of: folderID).count + files(in: folderID).count
    }
}

public struct CourseFolder: Sendable, Equatable, Identifiable {
    public var id: Int
    public var name: String
    public var parentID: Int?
    public var updatedAt: Date?
    /// Why you can't open it yet, while you can't.
    public var lock: ContentLock?
}

public struct CourseFile: Sendable, Equatable, Identifiable {
    public enum Kind: Sendable, Equatable {
        case pdf, document, presentation, spreadsheet, image, video, audio, archive, code, other
    }

    public var id: Int
    public var name: String
    public var folderID: Int?
    /// In bytes.
    public var size: Int?
    public var updatedAt: Date?
    public var kind: Kind
    /// Why you can't open it yet, while you can't.
    public var lock: ContentLock?
    /// The file's page in Canvas, where it can be previewed and downloaded.
    public var url: URL
}

extension CanvasClient {
    /// The course's folders and files. Canvas refuses this when the course's Files section is
    /// turned off for you.
    public func files(courseID: Int) async throws(CanvasError) -> CourseFiles {
        do {
            async let folders: [Lenient<RawFolder>] = getAll("/api/v1/courses/\(courseID)/folders")
            async let files: [Lenient<RawFile>] = getAll("/api/v1/courses/\(courseID)/files")
            return CourseFiles(
                folders: try await folders.compactMap(\.value),
                files: try await files.compactMap(\.value),
                courseID: courseID,
                baseURL: baseURL
            )
        } catch let error as CanvasError {
            throw error
        } catch {
            throw .cancelled
        }
    }
}

extension CourseFiles {
    /// Leaves out hidden folders, everything inside them, and hidden files: Canvas only lets
    /// you open those from a link.
    init(folders raw: [RawFolder], files rawFiles: [RawFile], courseID: Int, baseURL: URL) {
        let byID = Dictionary(raw.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        func isVisible(_ folder: RawFolder) -> Bool {
            var seen: Set<Int> = []
            var current: RawFolder? = folder
            while let folder = current, seen.insert(folder.id).inserted {
                if folder.hiddenForUser == true { return false }
                current = folder.parentFolderId.flatMap { byID[$0] }
            }
            return true
        }
        let visible = raw.filter(isVisible)
        rootID = visible.first { $0.parentFolderId == nil }?.id
        folders = Dictionary(visible.map { folder in
            (folder.id, CourseFolder(
                id: folder.id,
                name: folder.name.flatMap { $0.isEmpty ? nil : $0 } ?? "Untitled folder",
                parentID: folder.parentFolderId,
                updatedAt: parseCanvasDate(folder.updatedAt),
                lock: folder.lockedForUser == true
                    ? ContentLock(unlockAt: parseCanvasDate(folder.unlockAt), closedAt: parseCanvasDate(folder.lockAt))
                    : nil
            ))
        }, uniquingKeysWith: { first, _ in first })
        let shownFolders = Set(folders.keys)
        files = rawFiles
            .filter { $0.hiddenForUser != true && $0.folderId.map(shownFolders.contains) != false }
            .map { file in
                let name = [file.displayName, file.filename].compactMap { $0 }.first { !$0.isEmpty } ?? "Untitled file"
                return CourseFile(
                    id: file.id,
                    name: name,
                    folderID: file.folderId,
                    size: file.size,
                    updatedAt: parseCanvasDate(file.modifiedAt ?? file.updatedAt),
                    kind: CourseFile.Kind(mimeClass: file.mimeClass, name: name),
                    lock: ContentLock(lockedForUser: file.lockedForUser, info: file.lockInfo?.value),
                    url: baseURL.appending(path: "courses/\(courseID)/files/\(file.id)")
                )
            }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}

extension CourseFile.Kind {
    init(mimeClass: String?, name: String) {
        switch mimeClass {
        case "pdf": self = .pdf
        case "doc": self = .document
        case "ppt": self = .presentation
        case "xls": self = .spreadsheet
        case "image": self = .image
        case "video", "flash": self = .video
        case "audio": self = .audio
        case "zip": self = .archive
        case "code": self = .code
        case "html", "text":
            self = name.lowercased().hasSuffix(".csv") ? .spreadsheet : .document
        default: self = .other
        }
    }
}
