import CanvasKit
import SwiftUI

/// A folder of the course's files, like Canvas's Files page: its folders, then its files, with
/// sizes and dates, and a search across every file. Folders open in the app; files open in
/// Canvas, in the browser, where they can be previewed and downloaded.
struct FilesView: View {
    let courseID: Int
    /// nil for the course's top folder.
    let folderID: Int?

    @State private var query = ""

    var body: some View {
        CourseSubpage(
            courseID: courseID,
            title: "Files",
            part: \.files,
            isLoading: \.isLoadingFiles,
            open: { await $0.openFiles($1) },
            refresh: { await $0.refreshFiles($1) },
            canvasURL: { $0.url.appending(path: "files") }
        ) { course, _, files in
            TimelineView(.periodic(from: .now, by: 60)) { context in
                FolderContent(courseID: course.id, files: files, folderID: folderID ?? files.rootID, now: context.date, query: query)
            }
        }
        .searchable(text: $query, prompt: "Search all files")
    }
}

private struct FolderContent: View {
    let courseID: Int
    let files: CourseFiles
    let folderID: Int?
    let now: Date
    let query: String

    var body: some View {
        if !query.trimmingCharacters(in: .whitespaces).isEmpty {
            results
        } else if let folderID, folderID != files.rootID, files.folders[folderID] == nil {
            ContentUnavailableView(
                "Folder not found",
                systemImage: "questionmark.folder",
                description: Text("It may have been moved, hidden or deleted in Canvas.")
            )
        } else {
            folder
        }
    }

    @ViewBuilder
    private var folder: some View {
        let subfolders = files.subfolders(of: folderID)
        let inside = files.files(in: folderID)
        VStack(alignment: .leading, spacing: 16) {
            let path = files.path(to: folderID)
            if !path.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    Text((["Files"] + path.dropLast().map(\.name)).joined(separator: " › "))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Text(path.last!.name).font(.title2.weight(.semibold))
                }
                .accessibilityElement(children: .combine)
                .padding(.horizontal, 6)
                if let lock = path.last?.lock { LockLine(lock: lock, now: now).padding(.horizontal, 6) }
            }
            if subfolders.isEmpty && inside.isEmpty {
                EmptyText(path.isEmpty ? "This course has no files you can see." : "This folder is empty.")
            }
            if !subfolders.isEmpty {
                Panel(title: "Folders") {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(subfolders) { sub in
                            NavigationRow(route: .files(courseID: courseID, folderID: sub.id)) { folderRow(sub) }
                        }
                    }
                }
            }
            if !inside.isEmpty {
                Panel(title: "Files", subtitle: "Open in your browser") {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(inside) { file in
                            FileRow(file: file, now: now)
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var results: some View {
        let words = query.split(separator: " ").map(String.init)
        let found = files.files.filter { file in words.allSatisfy { file.name.localizedStandardContains($0) } }
        if found.isEmpty {
            EmptyText("No files match \u{201C}\(query)\u{201D}.")
        } else {
            Panel(title: "Matching files", subtitle: "Open in your browser") {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(found) { file in
                        FileRow(file: file, now: now, folder: location(of: file))
                    }
                }
            }
        }
    }

    /// "Lectures › Week 10", or nil for the top folder.
    private func location(of file: CourseFile) -> String? {
        let path = files.path(to: file.folderID)
        return path.isEmpty ? nil : path.map(\.name).joined(separator: " › ")
    }

    private func folderRow(_ folder: CourseFolder) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: folder.lock != nil ? "lock" : "folder")
                .foregroundStyle(.secondary)
                .frame(width: 20)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(folder.name).fontWeight(.medium)
                if let lock = folder.lock {
                    // What's inside a locked folder isn't listed, so there's no count to give.
                    LockLine(lock: lock, now: now)
                } else {
                    let count = files.count(in: folder.id)
                    Text(count == 1 ? "1 item" : "\(count) items").font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct FileRow: View {
    let file: CourseFile
    let now: Date
    /// Where it is, in search results.
    var folder: String? = nil

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        LinkRow(url: file.url, hint: "Opens in your browser") {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                if !typeSize.isAccessibilitySize {
                    Image(systemName: file.lock != nil ? "lock" : file.kind.systemImage)
                        .foregroundStyle(.secondary)
                        .frame(width: 20)
                        .accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(file.name).fontWeight(.medium).lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                    if let meta {
                        Text(meta).font(.caption).foregroundStyle(.secondary)
                    }
                    if let lock = file.lock { LockLine(lock: lock, now: now) }
                }
                Spacer(minLength: 8)
                if !typeSize.isAccessibilitySize {
                    Image(systemName: "arrow.up.right").font(.caption).foregroundStyle(.tertiary).accessibilityHidden(true)
                }
            }
            .accessibilityElement(children: .combine)
        }
    }

    /// "Lectures › Week 10 · 5.4 MB · Updated Dec 1 at 10:00 AM".
    private var meta: String? {
        let parts = [
            folder,
            file.size.map { Int64($0).formatted(.byteCount(style: .file)) },
            file.updatedAt.map { "Updated \(Format.dateAndTime($0, now: now))" }
        ].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

extension CourseFile.Kind {
    var systemImage: String {
        switch self {
        case .pdf: "doc.richtext"
        case .document: "doc.text"
        case .presentation: "rectangle.on.rectangle"
        case .spreadsheet: "tablecells"
        case .image: "photo"
        case .video: "film"
        case .audio: "waveform"
        case .archive: "doc.zipper"
        case .code: "chevron.left.forwardslash.chevron.right"
        case .other: "doc"
        }
    }
}
