import Foundation
import Testing
@testable import CanvasKit

private let canvas = URL(string: "https://school.example.edu")!

private func read(_ html: String) -> RichText {
    RichText(html: html, baseURL: canvas)
}

private func media(_ html: String) -> [CanvasMedia] {
    read(html).blocks.compactMap { if case .media(let media) = $0 { media } else { nil } }
}

@Suite("Pictures, videos and exponents in Canvas HTML")
struct RichTextMediaTests {
    @Test("Every address it gives out is a web page or an email address", arguments: [
        "javascript:alert(1)", "JAVASCRIPT:alert(1)", "java\tscript:alert(1)", "\u{1}javascript:alert(1)", "vbscript:x", "data:text/html,x",
        "file:///etc/passwd", "canvas-courses://x", "shortcuts://run-shortcut?name=x", "blob:https://x.example.com/1", "tel:+15555550100",
        "//elsewhere.example.com/x", "https://books.example.com", "mailto:prof@school.example.edu", "/courses/1", "#week-2", ""
    ])
    func schemes(address: String) {
        for html in [
            "<a href=\"\(address)\">x</a>", "<a href=\"\(address)\"><img src=/x.png></a>", "<img alt=x src=\"\(address)\">",
            "<img alt=x width=16 height=16 src=\"\(address)\">", "<iframe title=x src=\"\(address)\"></iframe>",
            "<video src=\"\(address)\"></video>", "<table><tr><td>a<td><a href=\"\(address)\">x</a></table>"
        ] {
            let text = read(html)
            for url in links(text.blocks) + text.links.map(\.url) {
                #expect(["https", "http", "mailto"].contains(url.scheme), "\(url)")
            }
            for media in text.blocks.compactMap({ if case .media(let media) = $0 { media } else { nil } }) {
                #expect(media.addresses.allSatisfy { ["https", "http"].contains($0.scheme) }, "\(media)")
            }
        }
    }

    @Test("Pictures stand on their own, small icons stay in the sentence, and trackers are dropped")
    func pictures() {
        #expect(outline(read("""
            <p>See<img src="/courses/1/files/2/preview" alt="Cell diagram">below.</p>
            <p>Press <img src="/star.png" alt="the star" width="16" height="16"> to save.
               <img src="/dot.png" role="presentation" width="16" height="16"></p>
            <img src="/t.gif" width="1" height="1"><img src="/t.gif" style="width: 2px">
            <table><tr><td>Prophase</td><td><img src="/p.png" alt="Prophase"></td></tr></table>
            """)) == [
            "See",
            "image: Cell diagram <https://school.example.edu/courses/1/files/2/preview>",
            "below.",
            "Press [Image: the star](https://school.example.edu/star.png) to save.",
            "| Prophase | image: Prophase <https://school.example.edu/p.png> |"
        ])
    }

    @Test("A picture that's a link keeps the link, even when it's marked as decoration")
    func linkedPictures() throws {
        let text = read("""
            <p><a href="/courses/1/files/9/download"><img src="/courses/1/files/5/preview" alt="Week 3 slides"></a></p>
            <a href="https://books.example.com"><img src="/cover.png" alt="" role="presentation"></a>
            <img src="/border.png" role="presentation">
            """)
        #expect(outline(text) == [
            "image: Week 3 slides <https://school.example.edu/courses/1/files/9/download> linked",
            "image: cover.png <https://books.example.com> linked",
            "image: border.png <https://school.example.edu/border.png>"
        ])
        #expect(media("<img src=/border.png role=presentation>").first?.isDecorative == true)
        // So a syllabus that's only a picture of a file still counts as that file.
        #expect(text.links.map(\.text) == ["Week 3 slides", "cover.png"])
        #expect(text.links.map(\.isFile) == [true, false])
    }

    @Test("Finds where each picture and video loads from, and which ones are from another site")
    func sources() throws {
        func file(_ path: String, _ id: String) -> CanvasMedia.Source { .canvasFile(id: id, original: URL(string: "https://school.example.edu\(path)")!) }
        for (path, id) in [
            ("/courses/1/files/22/preview?verifier=abc", "22"), ("/files/23/download", "23"),
            ("/users/5/files/24", "24"), ("/courses/1/files/7~25/preview", "7~25")
        ] {
            let picture = try #require(media("<img src=\"\(path)\">").first)
            #expect(picture.source == file(path, id))
            #expect(picture.site == nil)
        }
        // A file number on another site isn't one of Canvas's files, and neither is another port.
        let elsewhere = try #require(media("<img src='https://other.example.com/courses/1/files/22/preview' style='width: 240px; height: 50%'>").first)
        #expect(elsewhere.source == .web(URL(string: "https://other.example.com/courses/1/files/22/preview")!))
        #expect(elsewhere.site == "other.example.com")
        #expect(elsewhere.width == 240)
        #expect(elsewhere.height == nil)
        #expect(media("<img src='https://school.example.edu:8443/files/22/preview'>").first?.site == "school.example.edu")

        #expect(media("<iframe src='/media_attachments_iframe/31?type=video'></iframe>").first?.source == file("/media_attachments_iframe/31?type=video", "31"))
        let recording = try #require(media("<iframe data-media-type='audio' src='/media_objects_iframe/m-4kX_9?type=audio' title='Week 1'></iframe>").first)
        #expect(recording.source == .canvasRecording(id: "m-4kX_9"))
        #expect(recording.kind == .audio)
        #expect(outline(read("<iframe src='https://other.example.com/media_objects_iframe/m-4kX'></iframe>"))
            == ["embed: Embedded content <https://other.example.com/media_objects_iframe/m-4kX>"])
    }

    @Test("YouTube and Vimeo videos use the player that keeps the least about you", arguments: [
        ("https://www.youtube.com/embed/jNQXAC9IVRw?start=30&list=x&autoplay=0", "https://www.youtube-nocookie.com/embed/jNQXAC9IVRw?autoplay=1&playsinline=1&rel=0&start=30"),
        ("//www.youtube.com/embed/jNQXAC9IVRw", "https://www.youtube-nocookie.com/embed/jNQXAC9IVRw?autoplay=1&playsinline=1&rel=0"),
        ("https://youtu.be/jNQXAC9IVRw", "https://www.youtube-nocookie.com/embed/jNQXAC9IVRw?autoplay=1&playsinline=1&rel=0"),
        ("https://www.youtube.com/watch?v=jNQXAC9IVRw", "https://www.youtube-nocookie.com/embed/jNQXAC9IVRw?autoplay=1&playsinline=1&rel=0"),
        ("https://player.vimeo.com/video/76979871?h=8272103f6e&title=0", "https://player.vimeo.com/video/76979871?autoplay=1&playsinline=1&dnt=1&h=8272103f6e"),
        // Playlists, other pages and lookalikes open in the browser instead.
        ("https://www.youtube.com/embed/videoseries?list=PL1", nil),
        ("https://www.youtube.com/embed/%22onload=x", nil),
        ("https://www.youtube.com/redirect?q=https://evil.example.com", nil),
        ("https://youtube.com.evil.example.com/embed/jNQXAC9IVRw", nil),
        ("https://player.vimeo.com/showcase/123456", nil)
    ] as [(String, String?)])
    func players(address: String, player: String?) {
        let found = media("<iframe src=\"\(address)\"></iframe>").compactMap { media -> String? in
            if case .player(let player) = media.source { player.url.absoluteString } else { nil }
        }
        #expect(found.first == player)
    }

    @Test("Raised and lowered text keeps its meaning")
    func exponents() {
        #expect(outline(read("""
            <p>H<sub>2</sub>O, 10<sup>23</sup>, 10<sup>-3</sup>, 10<sup>&minus;5</sup>, e<sup>kt</sup>, x<sub>max</sub>, r<sup>q</sup></p>
            <p>Dec 1<sup>st</sup>, see note<sup><a href="#n1">[1]</a></sup>, <b>m<sup>2</sup></b></p>
            """)) == [
            "H₂O, 10²³, 10⁻³, 10⁻⁵, e^(kt), x_(max), r^q",
            "Dec 1st, see note[1], **m²**"
        ])
    }
}
