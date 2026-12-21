import Foundation

/// Minimal Canvas REST API client: auth, pagination, rate-limit retries, readable errors.
/// Ported from src/main/canvas.ts. The token is only ever sent to `baseURL`.
public struct CanvasClient: Sendable {
    public typealias Sleeper = @Sendable (Duration) async throws -> Void

    public let baseURL: URL
    private let token: String
    private let session: URLSession
    private let sleep: Sleeper
    private let redirectGuard: SameOriginRedirects

    /// How many times to back off and retry when Canvas says the rate limit was hit.
    public var maxRateLimitRetries = 4

    public init(
        baseURL: String,
        token: String,
        session: URLSession = .shared,
        sleep: @escaping Sleeper = { try await Task.sleep(for: $0) }
    ) throws(CanvasError) {
        let url = try normalizeBaseURL(baseURL)
        let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw CanvasError("Paste your Canvas access token.") }
        self.baseURL = url
        self.token = trimmed
        self.session = session
        self.sleep = sleep
        self.redirectGuard = SameOriginRedirects(origin: url)
    }

    public init(credentials: CanvasCredentials, session: URLSession = .shared) throws(CanvasError) {
        try self.init(baseURL: credentials.baseURL.absoluteString, token: credentials.token, session: session)
    }

    /// The credentials this client uses, for saving after a successful check.
    public var credentials: CanvasCredentials { CanvasCredentials(baseURL: baseURL, token: token) }

    /// The signed-in user. Also the cheapest way to check that a token works.
    public func currentUser() async throws(CanvasError) -> CanvasUser {
        try await get("/api/v1/users/self")
    }

    public func get<T: Decodable>(_ path: String, query: [URLQueryItem] = []) async throws(CanvasError) -> T {
        let (data, _) = try await send(buildURL(baseURL, path: path, query: query))
        return try decode(T.self, from: data, path: path)
    }

    /// Fetches every page of a list endpoint.
    public func getAll<T: Decodable>(
        _ path: String,
        query: [URLQueryItem] = [],
        maxPages: Int = 25
    ) async throws(CanvasError) -> [T] {
        let perPage = query.contains { $0.name == "per_page" } ? [] : [URLQueryItem(name: "per_page", value: "100")]
        var items: [T] = []
        var url: URL? = buildURL(baseURL, path: path, query: perPage + query)
        var page = 0
        while let current = url, page < maxPages {
            let (data, response) = try await send(current)
            items += try decode([T].self, from: data, path: path)
            // Only follow pagination links on the same Canvas site, so the token never goes elsewhere.
            url = nextLink(response.value(forHTTPHeaderField: "Link"))
                .flatMap { URL(string: $0, relativeTo: baseURL)?.absoluteURL }
                .flatMap { sameOrigin($0, baseURL) ? $0 : nil }
            page += 1
        }
        return items
    }

    private func send(_ url: URL) async throws(CanvasError) -> (Data, HTTPURLResponse) {
        var attempt = 0
        while true {
            var request = URLRequest(url: url, timeoutInterval: 20)
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            request.setValue("application/json", forHTTPHeaderField: "Accept")

            let data: Data
            let response: HTTPURLResponse
            do {
                let (body, raw) = try await session.data(for: request, delegate: redirectGuard)
                guard let http = raw as? HTTPURLResponse else { throw URLError(.badServerResponse) }
                data = body
                response = http
            } catch let error as URLError where error.code == .cancelled {
                throw .cancelled
            } catch {
                if error is CancellationError || Task.isCancelled { throw .cancelled }
                throw .unreachable(baseURL)
            }
            if (200..<300).contains(response.statusCode) { return (data, response) }

            let text = String(decoding: data, as: UTF8.self)
            // Canvas throttles with a 403 whose body says "Rate Limit Exceeded"; back off and retry.
            if response.statusCode == 403, text.range(of: "rate limit", options: .caseInsensitive) != nil {
                guard attempt < maxRateLimitRetries else {
                    throw .rateLimited
                }
                do {
                    try await sleep(.milliseconds(400 * (1 << attempt)))
                } catch {
                    throw .cancelled
                }
                attempt += 1
                continue
            }
            // Canvas also uses 401 for pages you're not allowed to see. Only a bad token comes with
            // a WWW-Authenticate header, so without it, and with that message, it's a refusal.
            var status = response.statusCode
            if status == 401,
               response.value(forHTTPHeaderField: "WWW-Authenticate") == nil,
               canvasMessage(text)?.range(of: "not authorized", options: .caseInsensitive) != nil {
                status = 403
            }
            throw errorFor(status: status, text: text, path: url.path())
        }
    }

    private func decode<T: Decodable>(_ type: T.Type, from data: Data, path: String) throws(CanvasError) -> T {
        do {
            return try CanvasJSON.decoder().decode(T.self, from: data)
        } catch {
            throw CanvasError("Canvas sent something unexpected for \(path).")
        }
    }
}

/// Decoding settings for Canvas responses: snake_case keys and ISO 8601 dates.
public enum CanvasJSON {
    public static func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let text = try container.decode(String.self)
            if let date = try? Date(text, strategy: .iso8601) { return date }
            if let date = try? Date(text, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)) {
                return date
            }
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Not an ISO 8601 date: \(text)")
        }
        return decoder
    }

    /// Writes the app's own data (DashboardData and friends) in the same shape the TypeScript
    /// app uses: ISO 8601 dates with milliseconds, like JavaScript's `toISOString()`.
    public static func encoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(isoMilliseconds(date))
        }
        return encoder
    }

    /// "2026-12-10T21:20:00.795Z". Rounds to the nearest millisecond; Foundation's own
    /// fractional-seconds format truncates, so .795 could come back as .794.
    static func isoMilliseconds(_ date: Date) -> String {
        let total = Int64((date.timeIntervalSince1970 * 1000).rounded())
        let (seconds, millis) = (total - ((total % 1000) + 1000) % 1000, ((total % 1000) + 1000) % 1000)
        let whole = Date(timeIntervalSince1970: Double(seconds) / 1000).formatted(.iso8601) // "…:00Z"
        return "\(whole.dropLast()).\(String(format: "%03lld", millis))Z"
    }
}

/// Refuses redirects to another site, so the Authorization header can't follow them there.
final class SameOriginRedirects: NSObject, URLSessionTaskDelegate, Sendable {
    let origin: URL

    init(origin: URL) {
        self.origin = origin
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest
    ) async -> URLRequest? {
        guard let target = request.url, sameOrigin(target, origin) else { return nil }
        return request
    }
}

private func canvasMessage(_ text: String) -> String? {
    guard let data = text.data(using: .utf8),
          let body = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    else { return nil }
    let errors: [[String: Any]] =
        if let list = body["errors"] as? [[String: Any]] { list }
        else if let one = body["errors"] as? [String: Any] { [one] }
        else { [] }
    return errors.lazy.compactMap { $0["message"] as? String }.first { !$0.isEmpty }
}

private func errorFor(status: Int, text: String, path: String) -> CanvasError {
    switch status {
    case 401:
        return CanvasError(
            "Canvas rejected the access token. It may have expired or been deleted. Make a new one in Canvas under Account → Settings → Approved Integrations.",
            status: 401
        )
    case 403:
        return CanvasError("Canvas didn't allow access to \(path).", status: 403)
    case 404:
        return CanvasError("Canvas couldn't find \(path).", status: 404)
    default:
        let detail = canvasMessage(text).map { ": \($0)" } ?? ""
        return CanvasError("Canvas returned an error (\(status))\(detail).", status: status)
    }
}
