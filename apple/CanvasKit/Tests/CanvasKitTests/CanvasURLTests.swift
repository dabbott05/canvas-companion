import Foundation
import Testing
@testable import CanvasKit

@Suite("Canvas addresses")
struct CanvasURLTests {
    @Test("Adds https and keeps only the site", arguments: [
        ("school.instructure.com", "https://school.instructure.com"),
        (" https://school.instructure.com/courses/12 ", "https://school.instructure.com"),
        ("HTTPS://School.Instructure.com/", "https://school.instructure.com"),
        ("https://school.instructure.com:443/x", "https://school.instructure.com"),
        ("https://canvas.example.edu:8443", "https://canvas.example.edu:8443"),
        ("http://localhost:4010/", "http://localhost:4010"),
        ("http://127.0.0.1:4010", "http://127.0.0.1:4010"),
        ("http://[::1]:4010/x", "http://[::1]:4010")
    ])
    func normalizes(input: String, expected: String) throws {
        #expect(try normalizeBaseURL(input).absoluteString == expected)
    }

    @Test("Refuses plain http for real sites")
    func refusesHTTP() {
        #expect(throws: CanvasError.self) { try normalizeBaseURL("http://school.instructure.com") }
        do {
            _ = try normalizeBaseURL("http://school.instructure.com")
        } catch {
            #expect(error.message.contains("https"))
        }
    }

    @Test("Refuses empty and non-web addresses", arguments: ["", "   ", "ftp://school.edu", "https://"])
    func refusesBadInput(input: String) {
        #expect(throws: CanvasError.self) { try normalizeBaseURL(input) }
    }

    @Test("Reads the next page out of the Link header")
    func readsNextLink() {
        let header = #"<https://s.edu/api/v1/courses?page=1>; rel="current", <https://s.edu/api/v1/courses?page=2>; rel="next", <https://s.edu/api/v1/courses?page=5>; rel="last""#
        #expect(nextLink(header) == "https://s.edu/api/v1/courses?page=2")
        #expect(nextLink(#"<https://s.edu/a?page=1>; rel="current""#) == nil)
        #expect(nextLink(nil) == nil)
    }

    @Test("Encodes query values fully and keeps their order")
    func buildsURL() {
        let url = buildURL(
            URL(string: "https://s.edu")!,
            path: "/api/v1/courses",
            query: [
                URLQueryItem(name: "include[]", value: "term"),
                URLQueryItem(name: "include[]", value: "favorites"),
                URLQueryItem(name: "start_date", value: "2026-12-10T00:00:00+00:00")
            ]
        )
        #expect(url.absoluteString ==
            "https://s.edu/api/v1/courses?include%5B%5D=term&include%5B%5D=favorites&start_date=2026-12-10T00%3A00%3A00%2B00%3A00")
    }
}
