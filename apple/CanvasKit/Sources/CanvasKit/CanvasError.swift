import Foundation

/// An error with a message that can be shown to the user as-is.
public struct CanvasError: Error, LocalizedError, Equatable, Sendable {
    public let message: String
    /// The HTTP status Canvas returned, when the error came from a response.
    public let status: Int?

    public init(_ message: String, status: Int? = nil) {
        self.message = message
        self.status = status
    }

    public var errorDescription: String? { message }

    /// Canvas rejected the token, so the user needs to connect again.
    public var isUnauthorized: Bool { status == 401 }
}
