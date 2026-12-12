import Foundation

/// An error with a message that can be shown to the user as-is.
public struct CanvasError: Error, LocalizedError, Equatable, Sendable {
    public let message: String
    /// The HTTP status Canvas returned, when the error came from a response.
    public let status: Int?
    /// The work was cancelled (for example, the screen that started it went away), so nothing
    /// actually went wrong. Callers should keep what they had rather than show an error.
    public let isCancelled: Bool

    public init(_ message: String, status: Int? = nil) {
        self.message = message
        self.status = status
        self.isCancelled = false
    }

    private init(cancelled message: String) {
        self.message = message
        self.status = nil
        self.isCancelled = true
    }

    public static let cancelled = CanvasError(cancelled: "The request was cancelled.")

    public var errorDescription: String? { message }

    /// Canvas rejected the token, so the user needs to connect again.
    public var isUnauthorized: Bool { status == 401 }
}
