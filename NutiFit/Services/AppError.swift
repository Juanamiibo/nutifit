import Foundation
import SwiftUI
import Observation
import os

/// Every error shown to the user goes through this type, so messages are consistent,
/// in English and actionable.
enum AppError: LocalizedError, Equatable {
    case validation(String)
    case offline
    case network(String)
    case importRestricted(String)
    case importFailed(String)
    case notificationsDenied
    case sharedFolder(String)
    case storage(String)

    var title: String {
        switch self {
        case .validation: return "Check the Details"
        case .offline: return "You’re Offline"
        case .network: return "Connection Problem"
        case .importRestricted, .importFailed: return "Import Problem"
        case .notificationsDenied: return "Notifications Are Off"
        case .sharedFolder: return "Folder Problem"
        case .storage: return "Couldn’t Save"
        }
    }

    var errorDescription: String? {
        switch self {
        case .validation(let message), .network(let message), .importRestricted(let message),
             .importFailed(let message), .sharedFolder(let message), .storage(let message):
            return message
        case .offline:
            return "This needs an internet connection. Everything stored on your iPhone keeps working; try again when you’re back online."
        case .notificationsDenied:
            return "Allow notifications for NutiFit in the Settings app to receive reminders."
        }
    }

    /// Maps system errors to user-facing ones.
    static func from(_ error: Error) -> AppError {
        if let appError = error as? AppError { return appError }
        if let urlError = error as? URLError {
            switch urlError.code {
            case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed, .internationalRoamingOff:
                return .offline
            case .timedOut:
                return .network("The server took too long to respond. Try again later.")
            default:
                return .network(urlError.localizedDescription)
            }
        }
        if let folderError = error as? FolderAccess.FolderError {
            return .sharedFolder(folderError.localizedDescription)
        }
        if let cocoa = error as? CocoaError {
            switch cocoa.code {
            case .fileReadNoPermission, .fileWriteNoPermission:
                return .sharedFolder("NutiFit doesn’t have permission to use this folder. Choose it again in Profile.")
            case .fileNoSuchFile, .fileReadNoSuchFile:
                return .sharedFolder("The folder or file couldn’t be found. It may have been moved or unshared.")
            case .fileWriteOutOfSpace:
                return .storage("There isn’t enough space (on the iPhone or in iCloud Drive).")
            default:
                break
            }
        }
        if let extraction = error as? DocumentExtractionError {
            return .importFailed(extraction.localizedDescription)
        }
        return .storage(error.localizedDescription)
    }
}

/// Centralised error presentation. Views call `report(_:)`; the root view shows the alert.
@MainActor
@Observable
final class ErrorCenter {
    struct Presented: Identifiable {
        let id = UUID()
        let error: AppError
    }

    var current: Presented?
    private let logger = Logger(subsystem: "NutiFit", category: "Errors")

    func report(_ error: Error, context: String? = nil) {
        let appError = AppError.from(error)
        logger.error("\(context ?? "error", privacy: .public): \(String(describing: error), privacy: .public)")
        current = Presented(error: appError)
    }

    /// Runs `work`, reporting any thrown error. Returns whether it succeeded.
    @discardableResult
    func attempt(_ context: String? = nil, _ work: () throws -> Void) -> Bool {
        do {
            try work()
            return true
        } catch {
            report(error, context: context)
            return false
        }
    }
}

extension View {
    /// Shows `ErrorCenter` errors as alerts. Applied once at the root of every sheet stack.
    func errorAlert(_ center: ErrorCenter) -> some View {
        modifier(ErrorAlertModifier(center: center))
    }
}

private struct ErrorAlertModifier: ViewModifier {
    @Bindable var center: ErrorCenter

    func body(content: Content) -> some View {
        content.alert(
            center.current?.error.title ?? "Error",
            isPresented: Binding(get: { center.current != nil }, set: { if !$0 { center.current = nil } }),
            presenting: center.current
        ) { _ in
            Button("OK", role: .cancel) { center.current = nil }
        } message: { presented in
            Text(presented.error.localizedDescription)
        }
    }
}
