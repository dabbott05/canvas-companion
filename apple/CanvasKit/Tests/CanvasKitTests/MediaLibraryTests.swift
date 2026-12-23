import CoreGraphics
import Foundation
import ImageIO
import Testing
@testable import CanvasKit

/// A plain picture of the given size, as PNG data.
private func png(width: Int = 30, height: Int = 20) -> Data {
    let context = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
    )!
    let data = NSMutableData()
    let destination = CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil)!
    CGImageDestinationAddImage(destination, context.makeImage()!, nil)
    CGImageDestinationFinalize(destination)
    return data as Data
}

@MainActor
@Suite("Media library")
struct MediaLibraryTests {
    /// Where Canvas really keeps files: another site, which must never get the token.
    let files = "files-\(UUID().uuidString.lowercased()).example.com"

    private func canvas(_ replies: [String: FakeCanvas.Reply], files served: [String: FakeCanvas.Reply] = [:]) -> FakeCanvas {
        let canvas = FakeCanvas { replies[$0.url!.path()] ?? .init(status: 404) }
        canvas.alsoServe(host: files) { served[$0.url!.path()] ?? .init(status: 404) }
        return canvas
    }

    private func media(_ html: String, on canvas: FakeCanvas) throws -> CanvasMedia {
        for case .media(let media) in RichText(html: html, baseURL: canvas.baseURL).blocks { return media }
        throw CanvasError("No media in \(html)")
    }

    /// Only Canvas's API may get the token.
    private func expectTokenOnlyInAPI(_ canvas: FakeCanvas) {
        for request in canvas.requests {
            let isAPI = request.url!.host() == canvas.host && request.url!.path().hasPrefix("/api/")
            #expect((request.value(forHTTPHeaderField: "Authorization") != nil) == isAPI, "\(request.url!)")
        }
    }

    @Test("A file in Canvas loads from the address the API gives, without the token, and only once")
    func canvasFile() async throws {
        let canvas = canvas(
            ["/api/v1/files/22/public_url": .init(body: #"{"public_url": "https://\#(files)/cell.png?signature=1"}"#)],
            files: ["/cell.png": .init(data: png())]
        )
        let library = MediaLibrary(client: try canvas.client(), session: canvas.session)
        let picture = try media("<img src='/courses/1/files/22/preview?verifier=abc&x=1'>", on: canvas)
        #expect(library.mayLoad(picture))

        #expect(try await library.image(picture).width == 30)
        #expect(library.loadedImage(picture) != nil)
        _ = try await library.image(picture)
        #expect(canvas.requestLines == [
            "GET \(canvas.host)/api/v1/files/22/public_url?verifier=abc",
            "GET \(files)/cell.png?signature=1"
        ])
        expectTokenOnlyInAPI(canvas)
    }

    @Test("When Canvas won't give an address, the instructor's own link is tried, without the token")
    func fallsBackToOriginal() async throws {
        let canvas = canvas([
            "/api/v1/files/22/public_url": .init(status: 403),
            "/courses/1/files/22/preview": .init(data: png())
        ])
        let library = MediaLibrary(client: try canvas.client(), session: canvas.session)
        #expect(try await library.image(media("<img src='/courses/1/files/22/preview'>", on: canvas)).height == 20)
        #expect(canvas.requests.count == 2)
        expectTokenOnlyInAPI(canvas)
    }

    @Test("A sign-in page, a missing file or a broken connection isn't a picture", arguments: [
        FakeCanvas.Reply(headers: ["Content-Type": "text/html"], body: "<title>Log in to Canvas</title>"),
        FakeCanvas.Reply(status: 404),
        FakeCanvas.Reply(failure: URLError(.notConnectedToInternet))
    ])
    func notAPicture(reply: FakeCanvas.Reply) async throws {
        let canvas = canvas(["/courses/1/files/22/preview": reply])
        let library = MediaLibrary(client: try canvas.client(), session: canvas.session)
        let picture = try media("<img src='/courses/1/files/22/preview'>", on: canvas)
        await #expect(throws: CanvasError.self) { try await library.image(picture) }
        #expect(library.loadedImage(picture) == nil)
    }

    @Test("A picture from another site waits until you choose to show it")
    func otherSite() throws {
        let canvas = canvas([:])
        let library = MediaLibrary(client: try canvas.client(), session: canvas.session)
        let picture = try media("<img src='https://\(files)/campus.png'>", on: canvas)
        #expect(!library.mayLoad(picture))
        library.allow(picture)
        #expect(library.mayLoad(picture))
        #expect(canvas.requests.isEmpty)
    }

    @Test("A huge picture is made smaller")
    func hugePicture() async throws {
        let canvas = canvas(["/banner.png": .init(data: png(width: 6000, height: 300))])
        let library = MediaLibrary(client: try canvas.client(), session: canvas.session)
        let image = try await library.image(media("<img src='/banner.png'>", on: canvas))
        #expect(image.width == 2400)
        #expect(image.height == 120)
    }

    @Test("A recording plays the best version Apple devices can, and the token isn't sent")
    func recording() async throws {
        let canvas = canvas(["/media_objects/m-1/info": .init(body: """
            {"media_id": "m-1", "media_sources": [
              {"content_type": "video/webm", "bitrate": "9000", "url": "https://\(files)/a.webm"},
              {"content_type": "video/mp4", "bitrate": "500", "url": "https://\(files)/small.mp4"},
              {"content_type": "video/mp4", "bitrate": 2000, "url": "https://\(files)/big.mp4"}]}
            """)])
        let library = MediaLibrary(client: try canvas.client(), session: canvas.session)
        let video = try media("<iframe src='/media_objects_iframe/m-1?type=video'></iframe>", on: canvas)
        #expect(try await library.address(of: video).absoluteString == "https://\(files)/big.mp4")
        expectTokenOnlyInAPI(canvas)
    }

    @Test("A recording with nothing playable says so")
    func recordingNotReady() async throws {
        let canvas = canvas(["/media_objects/m-1/info": .init(body: #"{"media_id": "m-1", "media_sources": null}"#)])
        let library = MediaLibrary(client: try canvas.client(), session: canvas.session)
        let video = try media("<iframe src='/media_objects_iframe/m-1'></iframe>", on: canvas)
        await #expect(throws: CanvasError.self) { try await library.address(of: video) }
    }
}
