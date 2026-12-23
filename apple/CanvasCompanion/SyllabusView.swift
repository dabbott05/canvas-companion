import CanvasKit
import SwiftUI

/// The course's syllabus page, as the instructor wrote it in Canvas. When the syllabus is a
/// file, the page links to it, and the link opens in the browser.
struct SyllabusView: View {
    let courseID: Int

    var body: some View {
        CourseSubpage(
            courseID: courseID,
            title: "Syllabus",
            part: \.syllabus,
            isLoading: \.isLoadingSyllabus,
            open: { await $0.openSyllabus($1) },
            refresh: { await $0.refreshSyllabus($1) },
            canvasURL: { $0.url.appending(path: "assignments/syllabus") }
        ) { _, _, syllabus in
            if syllabus.body.isEmpty {
                ContentUnavailableView {
                    Label("No syllabus in Canvas", systemImage: "list.bullet.rectangle")
                } description: {
                    Text("Your instructor hasn't written anything on the Syllabus page. It may be a file in the course instead.")
                } actions: {
                    Link("Open the Syllabus page in Canvas", destination: syllabus.url)
                }
            } else {
                VStack(alignment: .leading, spacing: 16) {
                    if !syllabus.files.isEmpty {
                        Panel(title: "The syllabus is a file", subtitle: "Opens in your browser") {
                            VStack(alignment: .leading, spacing: 0) {
                                ForEach(syllabus.files, id: \.url) { file in
                                    LinkRow(url: file.url, hint: "Opens in your browser") {
                                        Label(file.text, systemImage: "doc.richtext")
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                    }
                                }
                            }
                        }
                    }
                    RichTextView(text: syllabus.body)
                        .padding(16)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .cardBackground()
                }
            }
        }
    }
}
