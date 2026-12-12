import Foundation

// Address helpers: turning what the user typed into a Canvas origin, building request URLs,
// and reading Canvas's pagination links. Ported from src/main/canvas.ts.

private let localHosts: Set<String> = ["localhost", "127.0.0.1", "::1", "[::1]"]

/// Turns "school.instructure.com" or a pasted Canvas link into "https://school.instructure.com".
/// Plain http is only allowed for localhost, so the token is never sent unencrypted.
public func normalizeBaseURL(_ input: String) throws(CanvasError) -> URL {
    let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else {
        throw CanvasError("Enter your Canvas address, like school.instructure.com.")
    }
    let hasScheme = trimmed.range(of: #"^[a-z][a-z0-9+.-]*://"#, options: [.regularExpression, .caseInsensitive]) != nil
    let withScheme = hasScheme ? trimmed : "https://\(trimmed)"

    guard let components = URLComponents(string: withScheme),
          let scheme = components.scheme?.lowercased(),
          let host = components.host?.lowercased(), !host.isEmpty
    else {
        throw CanvasError("\"\(trimmed)\" doesn't look like a web address.")
    }
    guard scheme == "https" || scheme == "http" else {
        throw CanvasError("\"\(trimmed)\" isn't a web address.")
    }
    if scheme == "http" && !localHosts.contains(host) {
        throw CanvasError("Use an https:// address so your token is sent securely.")
    }

    var origin = URLComponents()
    origin.scheme = scheme
    origin.host = host
    if let port = components.port, port != defaultPort(for: scheme) { origin.port = port }
    guard let url = origin.url else {
        throw CanvasError("\"\(trimmed)\" doesn't look like a web address.")
    }
    return url
}

/// Builds `base` + `path` with the query items in order. Values are fully percent-encoded
/// (including "+" and "[]"), so Canvas reads them exactly as given.
public func buildURL(_ base: URL, path: String, query: [URLQueryItem] = []) -> URL {
    var components = URLComponents(url: base, resolvingAgainstBaseURL: false)!
    components.percentEncodedPath = path
    if !query.isEmpty {
        components.percentEncodedQuery = query
            .map { "\(encode($0.name))=\(encode($0.value ?? ""))" }
            .joined(separator: "&")
    }
    return components.url!
}

/// Reads the rel="next" URL out of Canvas's Link header.
public func nextLink(_ header: String?) -> String? {
    guard let header else { return nil }
    for part in header.split(separator: ",") {
        let pattern = #"<([^>]+)>\s*;\s*rel="?next"?"#
        if let match = part.range(of: pattern, options: .regularExpression) {
            let piece = part[match]
            if let open = piece.firstIndex(of: "<"), let close = piece.firstIndex(of: ">") {
                return String(piece[piece.index(after: open)..<close])
            }
        }
    }
    return nil
}

/// True when both URLs have the same scheme, host and port (the "origin").
func sameOrigin(_ a: URL, _ b: URL) -> Bool {
    guard let schemeA = a.scheme?.lowercased(), let schemeB = b.scheme?.lowercased() else { return false }
    return schemeA == schemeB
        && a.host()?.lowercased() == b.host()?.lowercased()
        && (a.port ?? defaultPort(for: schemeA)) == (b.port ?? defaultPort(for: schemeB))
}

private func defaultPort(for scheme: String) -> Int? {
    switch scheme {
    case "https": 443
    case "http": 80
    default: nil
    }
}

private let unreserved = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")

private func encode(_ value: String) -> String {
    value.addingPercentEncoding(withAllowedCharacters: unreserved) ?? value
}
