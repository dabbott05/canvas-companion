import Foundation
import Synchronization
@testable import CanvasKit

/// A fake Canvas site for one test: requests to its unique host are answered by `respond`,
/// and every request (to any registered host) is recorded. No network or server needed.
final class FakeCanvas: Sendable {
    struct Reply: Sendable {
        var status = 200
        var headers: [String: String] = ["Content-Type": "application/json"]
        var body: String = "{}"
        /// Sent instead of `body`, for things that aren't text.
        var data: Data? = nil
        /// Fail the request instead of answering, the way URLSession reports a dropped or cancelled request.
        var failure: URLError? = nil
    }

    typealias Responder = @Sendable (URLRequest) -> Reply

    let host: String
    let baseURL: URL
    let session: URLSession
    private let log = Mutex<[URLRequest]>([])

    init(_ respond: @escaping Responder) {
        host = "school-\(UUID().uuidString.lowercased()).example.edu"
        baseURL = URL(string: "https://\(host)")!
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubURLProtocol.self]
        session = URLSession(configuration: config)
        StubURLProtocol.register(host: host) { [self] request in
            record(request)
            return respond(request)
        }
    }

    /// Registers another host (e.g. a site the token must never reach) whose requests are recorded too.
    func alsoServe(host other: String, _ respond: @escaping Responder) {
        StubURLProtocol.register(host: other) { [self] request in
            record(request)
            return respond(request)
        }
    }

    private func record(_ request: URLRequest) {
        log.withLock { $0.append(request) }
    }

    var requests: [URLRequest] { log.withLock { $0 } }

    /// "GET /path?query" for each request, like the mock server's log.
    var requestLines: [String] {
        requests.map { request in
            let url = request.url!
            let query = url.query(percentEncoded: true).map { "?\($0)" } ?? ""
            return "\(request.httpMethod ?? "GET") \(url.host() ?? "")\(url.path(percentEncoded: true))\(query)"
        }
    }

    func client(token: String = "test-token") throws -> CanvasClient {
        try CanvasClient(baseURL: baseURL.absoluteString, token: token, session: session, sleep: { _ in })
    }
}

final class StubURLProtocol: URLProtocol {
    private static let routes = Mutex<[String: FakeCanvas.Responder]>([:])

    static func register(host: String, _ responder: @escaping FakeCanvas.Responder) {
        routes.withLock { $0[host] = responder }
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url, let host = url.host(),
              let responder = Self.routes.withLock({ $0[host] })
        else {
            client?.urlProtocol(self, didFailWithError: URLError(.cannotFindHost))
            return
        }
        let reply = responder(request)
        if let failure = reply.failure {
            client?.urlProtocol(self, didFailWithError: failure)
            return
        }
        let response = HTTPURLResponse(url: url, statusCode: reply.status, httpVersion: "HTTP/1.1", headerFields: reply.headers)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: reply.data ?? Data(reply.body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
