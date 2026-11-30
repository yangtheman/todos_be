import TodoApplication
import TodoDomain
import Vapor

/// Replaces Vapor's ErrorMiddleware so every error becomes `{"error": "..."}`
/// with the status code API.md requires.
public struct ErrorResponseMiddleware: AsyncMiddleware {
    public init() {}

    public func respond(to req: Request, chainingTo next: any AsyncResponder) async throws -> Response {
        do {
            return try await next.respond(to: req)
        } catch {
            let (status, message) = Self.map(error, logger: req.logger)
            return try await ErrorJSON(error: message).encodeResponse(status: status, for: req)
        }
    }

    static func map(_ error: any Error, logger: Logger) -> (HTTPResponseStatus, String) {
        switch error {
        case let e as DomainError: return (.badRequest, e.message)
        case let e as TodoNotFound: return (.notFound, "todo \(e.id) not found")
        case let e as any AbortError: return (e.status, e.reason)
        default:
            logger.report(error: error)
            return (.internalServerError, "internal server error")
        }
    }
}
