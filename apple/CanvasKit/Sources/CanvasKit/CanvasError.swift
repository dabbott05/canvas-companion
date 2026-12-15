import Foundation

/// An error with a message that can be shown to the user as-is.
public struct CanvasError: Error, LocalizedError, Equatable, Sendable {
    public let message: String
    /// The HTTP status Canvas returned, when the error came from a response.
    public let status: Int?
    private let kind: Kind

    private enum Kind: Equatable, Sendable {
        case failed
        case cancelled
        case unreachable
    }

    public init(_ message: String, status: Int? = nil) {
        self.init(message, status: status, kind: .failed)
    }

    private init(_ message: String, status: Int? = nil, kind: Kind) {
        self.message = message
        self.status = status
        self.kind = kind
    }

    /// The work was cancelled (for example, the screen that started it went away), so nothing
    /// actually went wrong. Callers should keep what they had rather than show an error.
    public static let cancelled = CanvasError("The request was cancelled.", kind: .cancelled)

    /// Canvas couldn't be reached at all: no internet, or the site is down or the address is wrong.
    public static func unreachable(_ baseURL: URL) -> CanvasError {
        CanvasError(
            "Couldn't reach \(baseURL.absoluteString). Check the address and your internet connection.",
            kind: .unreachable
        )
    }

    public var errorDescription: String? { message }

    public var isCancelled: Bool { kind == .cancelled }

    /// No answer from Canvas, as opposed to Canvas answering with an error. The app shows what it
    /// last saved and says it's offline.
    public var isUnreachable: Bool { kind == .unreachable }

    /// Canvas rejected the token, so the user needs to connect again.
    public var isUnauthorized: Bool { status == 401 }
}
