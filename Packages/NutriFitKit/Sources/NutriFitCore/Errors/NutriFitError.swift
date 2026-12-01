import Foundation

/// Errors NutriFit reports to the user. Every message is written in English for the
/// interface; underlying technical errors are kept in `persistence` for diagnosis.
public enum NutriFitError: Error, Equatable, Sendable, LocalizedError {
    /// A value entered by the user is not acceptable.
    case invalidInput(field: String, reason: String)
    /// The requested item no longer exists, or does not belong to the active profile.
    case notFound(item: String)
    /// A fixed limit was reached (for example the number of profiles).
    case limitReached(reason: String)
    /// An operation on personal data was attempted without an active profile.
    case noActiveProfile
    /// Reading or writing the local database failed.
    case persistence(operation: String, details: String)
    /// An online service could not be reached or answered unexpectedly.
    case network(service: String, details: String)

    /// Wraps any error so it can be shown to the user, keeping NutriFit errors as they are.
    public init(_ error: any Error, operation: String) {
        if let error = error as? NutriFitError {
            self = error
        } else {
            self = .persistence(operation: operation, details: String(describing: error))
        }
    }

    public var errorDescription: String? {
        switch self {
        case .invalidInput(let field, let reason):
            "\(field): \(reason)"
        case .notFound(let item):
            "The \(item) could not be found."
        case .limitReached(let reason):
            reason
        case .noActiveProfile:
            "Select a profile first."
        case .persistence(let operation, _):
            "Could not \(operation)."
        case .network(let service, _):
            "\(service) could not be reached."
        }
    }

    public var recoverySuggestion: String? {
        switch self {
        case .invalidInput:
            "Check the value and try again."
        case .notFound:
            "It may have been deleted. Go back and refresh."
        case .limitReached:
            nil
        case .noActiveProfile:
            "Choose or create a profile in the Profile tab."
        case .persistence(_, let details):
            "Your data was not changed. Details: \(details)"
        case .network(_, let details):
            "Check your internet connection, or use the local catalog or manual values. Details: \(details)"
        }
    }
}
