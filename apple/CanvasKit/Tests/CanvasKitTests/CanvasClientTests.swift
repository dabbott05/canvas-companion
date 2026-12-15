import Foundation
import Synchronization
import Testing
@testable import CanvasKit

@Suite("Canvas client")
struct CanvasClientTests {
    @Test("Sends the token and reads the user")
    func currentUser() async throws {
        let canvas = FakeCanvas { _ in .init(body: #"{"id": 1, "name": "Sam Rivera", "short_name": "Sam"}"#) }
        let user = try await canvas.client(token: "  secret-token \n").currentUser()

        #expect(user == CanvasUser(id: 1, name: "Sam Rivera", shortName: "Sam"))
        #expect(user.displayName == "Sam")
        let request = try #require(canvas.requests.first)
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer secret-token")
        #expect(request.url?.path() == "/api/v1/users/self")
    }

    @Test("A rejected token gives a clear 401 error")
    func unauthorized() async throws {
        let canvas = FakeCanvas { _ in .init(status: 401, body: #"{"errors":[{"message":"Invalid access token."}]}"#) }
        let error = await #expect(throws: CanvasError.self) { try await canvas.client().currentUser() }
        #expect(error?.status == 401)
        #expect(error?.isUnauthorized == true)
        #expect(error?.isUnreachable == false) // Canvas answered, so this isn't "offline"
        #expect(error?.message.contains("rejected the access token") == true)
    }

    @Test("Refuses an empty token before sending anything")
    func emptyToken() {
        #expect(throws: CanvasError("Paste your Canvas access token.")) {
            try CanvasClient(baseURL: "school.instructure.com", token: "   ")
        }
    }

    @Test("Follows every page, asking for 100 at a time")
    func pagination() async throws {
        let canvas = FakeCanvas { request in
            let page = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?
                .queryItems?.first { $0.name == "page" }?.value.flatMap(Int.init) ?? 1
            let host = request.url!.host()!
            let next = page < 3 ? #"<https://\#(host)/api/v1/courses?page=\#(page + 1)&per_page=100>; rel="next""# : ""
            return .init(headers: ["Link": next], body: "[{\"id\": \(page * 10)}, {\"id\": \(page * 10 + 1)}]")
        }
        let courses: [CanvasUser] = try await canvas.client().getAll("/api/v1/courses")

        #expect(courses.map(\.id) == [10, 11, 20, 21, 30, 31])
        #expect(canvas.requests.count == 3)
        #expect(canvas.requestLines.first?.contains("per_page=100") == true)
    }

    @Test("Never follows a pagination link to another site")
    func paginationStaysOnSite() async throws {
        let canvas = FakeCanvas { _ in
            .init(headers: ["Link": #"<https://attacker.example.com/steal?page=2>; rel="next""#], body: #"[{"id": 1}]"#)
        }
        canvas.alsoServe(host: "attacker.example.com") { _ in .init(body: #"[{"id": 666}]"#) }
        let items: [CanvasUser] = try await canvas.client().getAll("/api/v1/courses")

        #expect(items.map(\.id) == [1])
        #expect(canvas.requests.allSatisfy { $0.url?.host() == canvas.host })
    }

    @Test("Stops after maxPages")
    func maxPages() async throws {
        let canvas = FakeCanvas { request in
            .init(headers: ["Link": "<https://\(request.url!.host()!)/api/v1/x?page=next>; rel=\"next\""], body: #"[{"id": 1}]"#)
        }
        let items: [CanvasUser] = try await canvas.client().getAll("/api/v1/x", maxPages: 4)
        #expect(items.count == 4)
    }

    @Test("Backs off and retries when Canvas rate-limits")
    func rateLimitRetry() async throws {
        let calls = Counter()
        let canvas = FakeCanvas { _ in
            calls.next() == 0
                ? .init(status: 403, body: "403 Forbidden (Rate Limit Exceeded)")
                : .init(body: #"[{"id": 7}]"#)
        }
        let items: [CanvasUser] = try await canvas.client().getAll("/api/v1/courses/102/assignment_groups")
        #expect(items.map(\.id) == [7])
        #expect(canvas.requests.count == 2)
    }

    @Test("Gives up after the retry limit")
    func rateLimitGivesUp() async throws {
        let canvas = FakeCanvas { _ in .init(status: 403, body: "Rate Limit Exceeded") }
        var client = try canvas.client()
        client.maxRateLimitRetries = 2
        let error = await #expect(throws: CanvasError.self) { try await client.currentUser() }
        #expect(error?.status == 403)
        #expect(canvas.requests.count == 3)
    }

    @Test("A plain 403 isn't retried")
    func forbidden() async throws {
        let canvas = FakeCanvas { _ in .init(status: 403, body: #"{"status":"unauthorized"}"#) }
        let error = await #expect(throws: CanvasError.self) { try await canvas.client().currentUser() }
        #expect(error?.message == "Canvas didn't allow access to /api/v1/users/self.")
        #expect(canvas.requests.count == 1)
    }

    @Test("Shows Canvas's own message for other errors")
    func serverError() async throws {
        let canvas = FakeCanvas { _ in .init(status: 500, body: #"{"errors":{"message":"Something broke"}}"#) }
        let error = await #expect(throws: CanvasError.self) { try await canvas.client().currentUser() }
        #expect(error?.message == "Canvas returned an error (500): Something broke.")
    }

    @Test("A list endpoint that doesn't return a list is an error")
    func notAList() async throws {
        let canvas = FakeCanvas { _ in .init(body: #"{"id": 1}"#) }
        await #expect(throws: CanvasError("Canvas sent something unexpected for /api/v1/courses.")) {
            let _: [CanvasUser] = try await canvas.client().getAll("/api/v1/courses")
        }
    }

    @Test("An unreachable site gives a readable error")
    func unreachable() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubURLProtocol.self]
        let client = try CanvasClient(
            baseURL: "nowhere-\(UUID().uuidString.lowercased()).example.edu",
            token: "t",
            session: URLSession(configuration: config)
        )
        let error = await #expect(throws: CanvasError.self) { try await client.currentUser() }
        #expect(error?.message.hasPrefix("Couldn't reach https://nowhere-") == true)
        #expect(error?.isUnreachable == true)
    }

    @Test("A request in a cancelled task is reported as cancelled, not as a connection problem")
    func cancelledTask() async throws {
        let client = try FakeCanvas { _ in .init(body: #"{"id": 1, "name": "Sam"}"#) }.client()
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await client.currentUser()
        }
        await #expect(throws: CanvasError.cancelled) { try await task.value }
    }

    @Test("Follows redirects on the same site but refuses ones to another site")
    func redirects() async throws {
        let site = URL(string: "https://school.instructure.com")!
        let guardDelegate = SameOriginRedirects(origin: site)
        let task = URLSession.shared.dataTask(with: site.appending(path: "/api/v1/users/self")) // never resumed
        let response = HTTPURLResponse(url: task.originalRequest!.url!, statusCode: 302, httpVersion: nil, headerFields: nil)!

        let sameSite = URLRequest(url: URL(string: "https://school.instructure.com/login/redirect")!)
        let otherSite = URLRequest(url: URL(string: "https://attacker.example.com/steal")!)
        let downgraded = URLRequest(url: URL(string: "http://school.instructure.com/api/v1/users/self")!)

        #expect(await guardDelegate.urlSession(.shared, task: task, willPerformHTTPRedirection: response, newRequest: sameSite) == sameSite)
        #expect(await guardDelegate.urlSession(.shared, task: task, willPerformHTTPRedirection: response, newRequest: otherSite) == nil)
        #expect(await guardDelegate.urlSession(.shared, task: task, willPerformHTTPRedirection: response, newRequest: downgraded) == nil)
    }

    @Test("Decodes Canvas dates with and without fractional seconds")
    func dates() throws {
        struct Item: Decodable { let dueAt: Date }
        let decoder = CanvasJSON.decoder()
        let plain = try decoder.decode(Item.self, from: Data(#"{"due_at": "2026-12-10T05:59:59Z"}"#.utf8))
        let fractional = try decoder.decode(Item.self, from: Data(#"{"due_at": "2026-12-10T05:59:59.250Z"}"#.utf8))
        #expect(plain.dueAt.timeIntervalSince1970 == 1_796_882_399)
        #expect(fractional.dueAt.timeIntervalSince1970 == 1_796_882_399.25)
    }
}

/// Counts calls across concurrent closures.
final class Counter: Sendable {
    private let value = Mutex(0)
    func next() -> Int { value.withLock { defer { $0 += 1 }; return $0 } }
}
