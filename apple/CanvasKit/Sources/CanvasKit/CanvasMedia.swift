import CoreGraphics
import Foundation
import ImageIO

/// A picture, video or recording in Canvas HTML. Reading the HTML loads nothing: the app asks a
/// `MediaLibrary` when it's time to show one.
public struct CanvasMedia: Sendable, Hashable {
    public enum Kind: Sendable, Hashable {
        case image, video, audio
    }

    public enum Source: Sendable, Hashable {
        /// A file in Canvas. Its own address needs a sign-in, so Canvas is asked for one that doesn't.
        case canvasFile(id: String, original: URL)
        /// Something recorded or uploaded with Canvas's media recorder.
        case canvasRecording(id: String)
        /// A file that loads from its own address.
        case web(URL)
        /// A video that only plays in its site's own player.
        case player(EmbeddedPlayer)
    }

    public let kind: Kind
    public let source: Source
    /// The instructor's description of it, or its file name.
    public let name: String?
    /// The instructor marked the picture as decoration, so VoiceOver skips it.
    public let isDecorative: Bool
    /// What to open in the browser: the page the instructor linked it to, or the media itself.
    public let link: URL
    /// The instructor linked it to another page.
    public let isLinked: Bool
    /// The size the instructor gave it, in points.
    public let width: Double?
    public let height: Double?
    /// The other site it comes from, or nil when it's in Canvas. Loading something from another
    /// site tells that site you opened the page, so the app asks first.
    public let site: String?

    /// "Image: Cell diagram", for where only words fit.
    public var label: String { Self.label(kind.name, name) }

    static func label(_ kind: String, _ name: String?) -> String { name.map { "\(kind): \($0)" } ?? kind }
}

extension CanvasMedia.Kind {
    var name: String {
        switch self {
        case .image: "Image"
        case .video: "Video"
        case .audio: "Audio"
        }
    }
}

/// Where a file in Canvas loads from, without a sign-in.
struct RawPublicURL: Decodable, Sendable {
    let publicUrl: String?
}

/// A YouTube or Vimeo video. Other sites' players often need a sign-in, so those open in the browser.
public struct EmbeddedPlayer: Sendable, Hashable {
    public let service: String
    /// The player alone, in the form that keeps the least about who's watching.
    public let url: URL

    /// Nil when the address isn't a video on one of those sites. The player's address is built from
    /// the video's number, so nothing else in the instructor's link is used.
    init?(_ address: URL) {
        guard let host = address.host()?.lowercased(), let parts = URLComponents(url: address, resolvingAgainstBaseURL: true) else { return nil }
        let path = address.path().split(separator: "/").map(String.init)
        func query(_ name: String) -> String? { parts.queryItems?.first { $0.name == name }?.value }
        var player = URLComponents()
        player.scheme = "https"
        player.queryItems = [URLQueryItem(name: "autoplay", value: "1"), URLQueryItem(name: "playsinline", value: "1")]

        switch host {
        case "youtube.com", "www.youtube.com", "m.youtube.com", "youtube-nocookie.com", "www.youtube-nocookie.com", "youtu.be":
            let id: String? = if host == "youtu.be" { path.first }
                else if path.first == "embed", path.count == 2 { path[1] }
                else if path.first == "watch" { query("v") }
                else { nil }
            guard let id, id != "videoseries", id.wholeMatch(of: /[A-Za-z0-9_-]{6,20}/) != nil else { return nil }
            service = "YouTube"
            player.host = "www.youtube-nocookie.com"
            player.path = "/embed/\(id)"
            player.queryItems?.append(URLQueryItem(name: "rel", value: "0"))
            if let start = query("start").flatMap({ Int($0) }), start > 0 {
                player.queryItems?.append(URLQueryItem(name: "start", value: String(start)))
            }
        case "player.vimeo.com", "vimeo.com", "www.vimeo.com":
            guard let id = host == "player.vimeo.com" ? (path.first == "video" ? path.dropFirst().first : nil) : path.first,
                  id.wholeMatch(of: /[0-9]{5,15}/) != nil else { return nil }
            service = "Vimeo"
            player.host = "player.vimeo.com"
            player.path = "/video/\(id)"
            player.queryItems?.append(URLQueryItem(name: "dnt", value: "1"))
            // Unlisted videos only play with this.
            if let hash = query("h"), hash.wholeMatch(of: /[0-9a-f]{6,20}/) != nil {
                player.queryItems?.append(URLQueryItem(name: "h", value: hash))
            }
        default:
            return nil
        }
        guard let url = player.url else { return nil }
        self.url = url
    }
}

/// Loads the pictures and videos in one course. Pictures are kept in memory only, and go away
/// with the course page when you disconnect.
///
/// Canvas's API gets the token, through `CanvasClient`. The requests here never carry it, so it
/// can't reach the servers the files are really on.
@MainActor
public final class MediaLibrary {
    private final class Entry {
        let image: CGImage
        init(_ image: CGImage) { self.image = image }
    }

    private let client: CanvasClient
    private let session: URLSession
    private let images = NSCache<NSURL, Entry>()
    /// The pictures from other sites you chose to show.
    private var allowed: Set<CanvasMedia> = []

    /// Saves nothing on the device, and neither sends nor keeps cookies.
    private nonisolated static let privateSession: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.timeoutIntervalForRequest = 30
        return URLSession(configuration: config)
    }()

    public init(client: CanvasClient, session: URLSession? = nil) {
        self.client = client
        self.session = session ?? Self.privateSession
        images.totalCostLimit = 100_000_000 // bytes
    }

    /// Whether it can load without asking: it's in Canvas, or you already chose to show it.
    public func mayLoad(_ media: CanvasMedia) -> Bool { media.site == nil || allowed.contains(media) }

    public func allow(_ media: CanvasMedia) { allowed.insert(media) }

    public func loadedImage(_ media: CanvasMedia) -> CGImage? { images.object(forKey: media.key)?.image }

    public func image(_ media: CanvasMedia) async throws(CanvasError) -> CGImage {
        if let image = loadedImage(media) { return image }
        let data = try await data(at: try await address(of: media))
        guard let image = await decodeImage(data) else { throw CanvasError("This isn't a picture the app can show.") }
        images.setObject(Entry(image), forKey: media.key, cost: image.bytesPerRow * image.height)
        return image
    }

    /// Where it loads from, without a token. Canvas's addresses stop working after a while, so ask
    /// for one each time.
    public func address(of media: CanvasMedia) async throws(CanvasError) -> URL {
        switch media.source {
        case .web(let url):
            return url
        case .player(let player):
            return player.url
        case .canvasFile(let id, let original):
            // The instructor's link can carry what gives you access to a file you can't browse to.
            let access = URLComponents(url: original, resolvingAgainstBaseURL: true)?.queryItems ?? []
            do {
                let file: RawPublicURL = try await client.get(
                    "/api/v1/files/\(id)/public_url", query: access.filter { ["verifier", "location"].contains($0.name) }
                )
                if let url = canvasLink(file.publicUrl, on: client.baseURL) { return url }
            } catch where error.isRefused {
                // The original may still work by itself.
            }
            return original
        case .canvasRecording(let id):
            let info = try await data(at: client.baseURL.appending(path: "media_objects/\(id)/info"))
            guard let url = bestSource(in: info, on: client.baseURL) else { throw CanvasError("Canvas has no version of this that the app can play.") }
            return url
        }
    }

    private func data(at url: URL) async throws(CanvasError) -> Data {
        do {
            let (data, response) = try await session.data(for: URLRequest(url: url))
            guard let status = (response as? HTTPURLResponse)?.statusCode, (200..<300).contains(status) else {
                throw CanvasError("It couldn't be loaded.")
            }
            return data
        } catch let error as CanvasError {
            throw error
        } catch {
            if Task.isCancelled || (error as? URLError)?.code == .cancelled { throw .cancelled }
            throw CanvasError("It couldn't be loaded.")
        }
    }
}

private extension CanvasMedia {
    var key: NSURL {
        switch source {
        case .canvasFile(_, let url), .web(let url): url as NSURL
        case .canvasRecording, .player: link as NSURL
        }
    }
}

/// Big enough for any screen the app draws on. A huge picture is made smaller as it's read.
private let largestSide = 2400

/// Nil when it isn't a picture, like the sign-in page Canvas sends instead of a file.
@concurrent
private func decodeImage(_ data: Data) async -> CGImage? {
    guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
    return CGImageSourceCreateThumbnailAtIndex(source, 0, [
        kCGImageSourceCreateThumbnailFromImageAlways: true,
        kCGImageSourceCreateThumbnailWithTransform: true,
        kCGImageSourceShouldCacheImmediately: true,
        kCGImageSourceThumbnailMaxPixelSize: largestSide
    ] as CFDictionary)
}

/// Canvas keeps several versions of a recording. This picks the best one Apple devices play.
private func bestSource(in info: Data, on baseURL: URL) -> URL? {
    guard let info = try? JSONSerialization.jsonObject(with: info) as? [String: Any] else { return nil }
    func number(_ value: Any?) -> Double { (value as? NSNumber)?.doubleValue ?? (value as? String).flatMap { Double($0) } ?? 0 }
    let playable = (info["media_sources"] as? [[String: Any]] ?? []).filter { source in
        let type = (source["content_type"] as? String)?.lowercased() ?? ""
        return ["mp4", "mpeg", "mp3", "m4a", "quicktime"].contains { type.contains($0) }
    }
    let best = playable.max { number($0["bitrate"]) < number($1["bitrate"]) }
    return canvasLink(best?["url"] as? String, on: baseURL)
}
