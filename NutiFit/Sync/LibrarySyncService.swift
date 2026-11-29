import Foundation
import CloudKit
import SwiftData
import UIKit
import Observation
import os

/// Sync status shown in Profile → iCloud & Sharing.
enum SyncPhase: Equatable {
    case disabled(String)
    case noAccount
    case idle
    case syncing
    case failed(String)

    var label: String {
        switch self {
        case .disabled: return "Off"
        case .noAccount: return "Not signed in to iCloud"
        case .idle: return "Up to date"
        case .syncing: return "Syncing…"
        case .failed: return "Needs attention"
        }
    }

    var systemImage: String {
        switch self {
        case .disabled: return "icloud.slash"
        case .noAccount: return "person.crop.circle.badge.exclamationmark"
        case .idle: return "checkmark.icloud"
        case .syncing: return "arrow.triangle.2.circlepath.icloud"
        case .failed: return "exclamationmark.icloud"
        }
    }

    var detail: String? {
        switch self {
        case .disabled(let reason), .failed(let reason): return reason
        case .noAccount: return "Recipes are saved on this iPhone and will sync after you sign in to iCloud in Settings."
        case .idle, .syncing: return nil
        }
    }
}

enum LibraryRole: Equatable {
    case unknown
    /// Own library, not shared with anyone.
    case notShared
    /// Own library shared with `participants` people.
    case owner(participants: Int)
    /// Library shared by someone else.
    case participant(ownerName: String?)
}

/// Main-actor facade over `LibrarySyncEngine` plus CKShare management.
@MainActor
@Observable
final class LibrarySyncService: LibrarySyncing {
    private(set) var phase: SyncPhase
    private(set) var lastSyncDate: Date?
    private(set) var role: LibraryRole = .unknown
    /// Own recipes that could be moved into a library the user just joined.
    private(set) var ownRecipesToMove = 0
    /// Last informational message (conflict copies, lost access…).
    private(set) var notice: String?
    private(set) var activeLocation: LibraryLocation

    let cloudContainer: CKContainer?
    private let modelContainer: ModelContainer
    private let errors: ErrorCenter
    private var engine: LibrarySyncEngine?
    private var isStarting = false
    /// An invitation opened before the sync engine finished starting (cold launch).
    private var pendingShareMetadata: CKShare.Metadata?
    private var sharingDelegate: SharingDelegate?
    private let logger = Logger(subsystem: "NutiFit", category: "LibrarySyncService")
    private static let locationKey = "sync.activeLibraryLocation"

    init(modelContainer: ModelContainer, configuration: AppConfiguration, errors: ErrorCenter) {
        self.modelContainer = modelContainer
        self.errors = errors
        if let data = UserDefaults.standard.data(forKey: Self.locationKey),
           let stored = try? JSONDecoder().decode(LibraryLocation.self, from: data) {
            activeLocation = stored
        } else {
            activeLocation = .own
        }
        if configuration.cloudKitEnabled, let identifier = configuration.libraryContainerID {
            cloudContainer = CKContainer(identifier: identifier)
            phase = .idle
        } else {
            cloudContainer = nil
            phase = .disabled(configuration.isRunningTests
                ? "iCloud is not used while testing."
                : "This build of NutiFit has iCloud turned off. Recipes are stored on this iPhone only. See the README to enable iCloud.")
        }
    }

    var isAvailable: Bool { cloudContainer != nil }

    func start() {
        guard let cloudContainer, engine == nil, !isStarting else { return }
        isStarting = true
        let modelContainer = modelContainer
        let installationID = AppConfiguration.installationID
        Task {
            // Created off the main thread so the actor's ModelContext (and all sync
            // work) doesn't run on the main thread.
            let engine = await Task.detached {
                LibrarySyncEngine(modelContainer: modelContainer, cloudContainer: cloudContainer, installationID: installationID) { [weak self] event in
                    await self?.handle(event)
                }
            }.value
            self.engine = engine
            isStarting = false
            await checkAccount()
            await engine.start()
            if let pending = pendingShareMetadata {
                pendingShareMetadata = nil
                await acceptShare(pending)
            }
            await refreshRole()
        }
    }

    // MARK: LibrarySyncing

    func recipeSaved(id: UUID, location: LibraryLocation) {
        guard let engine else { return }
        Task { await engine.enqueueSave(id: id, location: location) }
    }

    func recipeDeleted(id: UUID, location: LibraryLocation) {
        guard let engine else { return }
        Task { await engine.enqueueDelete(id: id, location: location) }
    }

    // MARK: Actions

    func syncNow() async {
        guard let engine else { return }
        await checkAccount()
        await engine.syncNow()
        await refreshRole()
    }

    func checkAccount() async {
        guard let cloudContainer else { return }
        do {
            switch try await cloudContainer.accountStatus() {
            case .available:
                if phase != .syncing { phase = .idle }
            case .noAccount:
                phase = .noAccount
            case .restricted:
                phase = .disabled("iCloud is restricted on this iPhone (Screen Time or device management).")
            case .temporarilyUnavailable:
                phase = .failed("iCloud is temporarily unavailable. Changes are kept on this iPhone and will sync later.")
            case .couldNotDetermine:
                phase = .failed("The iCloud account status couldn’t be determined.")
            @unknown default:
                phase = .failed("Unknown iCloud account status.")
            }
        } catch {
            phase = .failed(AppError.from(error).localizedDescription)
        }
    }

    /// Creates (or fetches) the zone-wide share for the user's own library and presents
    /// Apple's sharing sheet, where the user invites the other person (Messages, Mail, link…).
    func presentSharingController() async {
        guard let cloudContainer else {
            errors.report(AppError.iCloudUnavailable("iCloud is turned off in this build."))
            return
        }
        guard activeLocation.isOwn else {
            errors.report(AppError.validation("You’re using a library shared by someone else. Only its owner can invite people."))
            return
        }
        do {
            let share = try await ownLibraryShare(createIfNeeded: true)
            guard let share else { return }
            let controller = UICloudSharingController(share: share, container: cloudContainer)
            controller.availablePermissions = [.allowPrivate, .allowReadWrite]
            let delegate = SharingDelegate { [weak self] in
                Task { await self?.refreshRole() }
            } onError: { [weak self] error in
                self?.errors.report(error, context: "Sharing")
            }
            sharingDelegate = delegate
            controller.delegate = delegate
            Self.topViewController()?.present(controller, animated: true)
        } catch {
            errors.report(error, context: "Create share")
        }
    }

    /// Called by the scene delegate when the user opens an invitation link.
    func acceptShare(_ metadata: CKShare.Metadata) async {
        guard let cloudContainer, metadata.containerIdentifier == cloudContainer.containerIdentifier else {
            errors.report(AppError.sync("This invitation isn’t for NutiFit’s recipe library, or iCloud is turned off in this build."))
            return
        }
        guard engine != nil else {
            // Accepted as soon as `start()` has created the sync engine.
            pendingShareMetadata = metadata
            return
        }
        do {
            _ = try await cloudContainer.accept(metadata)
            let zoneID = metadata.share.recordID.zoneID
            setActiveLocation(LibraryLocation(zoneID: zoneID))
            await engine?.fetchSharedChanges()
            ownRecipesToMove = await engine?.countOwnRecipes() ?? 0
            notice = "You joined the shared recipe library. New recipes you create are added to it."
            await refreshRole()
        } catch {
            errors.report(error, context: "Accept share")
        }
    }

    /// Participant: stop using the shared library. Recipes from it are removed from this iPhone.
    func leaveSharedLibrary() async {
        guard let cloudContainer, !activeLocation.isOwn else { return }
        let location = activeLocation
        do {
            _ = try await cloudContainer.sharedCloudDatabase.modifyRecordZones(saving: [], deleting: [location.zoneID])
            await engine?.removeLocalRecipes(in: location)
            setActiveLocation(.own)
            ownRecipesToMove = 0
            notice = "You left the shared library."
            await refreshRole()
        } catch {
            errors.report(error, context: "Leave share")
        }
    }

    /// Participant: copy own recipes created before joining into the shared library.
    func moveOwnRecipesToSharedLibrary() async {
        guard !activeLocation.isOwn else { return }
        await engine?.moveOwnRecipes(to: activeLocation)
        ownRecipesToMove = 0
    }

    func dismissNotice() { notice = nil }

    func refreshRole() async {
        guard let cloudContainer else {
            role = .notShared
            return
        }
        do {
            if activeLocation.isOwn {
                if let share = try await ownLibraryShare(createIfNeeded: false) {
                    role = .owner(participants: share.participants.filter { $0.role != .owner }.count)
                } else {
                    role = .notShared
                }
            } else {
                let shareID = CKRecord.ID(recordName: CKRecordNameZoneWideShare, zoneID: activeLocation.zoneID)
                let share = try? await cloudContainer.sharedCloudDatabase.record(for: shareID) as? CKShare
                let name = share?.owner.userIdentity.nameComponents.map { PersonNameComponentsFormatter().string(from: $0) }
                role = .participant(ownerName: name)
            }
        } catch {
            logger.info("Role refresh failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    // MARK: Private

    private func ownLibraryShare(createIfNeeded: Bool) async throws -> CKShare? {
        guard let cloudContainer else { return nil }
        let database = cloudContainer.privateCloudDatabase
        let zoneID = LibrarySyncEngine.ownZoneID
        let shareID = CKRecord.ID(recordName: CKRecordNameZoneWideShare, zoneID: zoneID)
        do {
            if let existing = try await database.record(for: shareID) as? CKShare { return existing }
        } catch let error as CKError where error.code == .unknownItem || error.code == .zoneNotFound {
            // No share yet.
        }
        guard createIfNeeded else { return nil }

        _ = try await database.modifyRecordZones(saving: [CKRecordZone(zoneID: zoneID)], deleting: [])
        let share = CKShare(recordZoneID: zoneID)
        share[CKShare.SystemFieldKey.title] = "NutiFit Recipe Library" as CKRecordValue
        share.publicPermission = .none   // invitation only: never "anyone with the link"
        let result = try await database.modifyRecords(saving: [share], deleting: [])
        guard let saved = try result.saveResults[share.recordID]?.get() as? CKShare else {
            throw AppError.sync("The share couldn’t be created. Try again.")
        }
        return saved
    }

    private func setActiveLocation(_ location: LibraryLocation) {
        activeLocation = location
        if let data = try? JSONEncoder().encode(location) {
            UserDefaults.standard.set(data, forKey: Self.locationKey)
        }
    }

    private func handle(_ event: LibrarySyncEvent) async {
        switch event {
        case .syncing:
            if phase == .idle { phase = .syncing }
        case .synced(let date):
            if phase == .syncing || phase == .idle { phase = .idle }
            lastSyncDate = date
        case .failed(let message):
            phase = .failed(message)
        case .accountChanged:
            await checkAccount()
            await refreshRole()
        case .sharedZoneAvailable(let zoneName, let ownerName):
            // After reinstalling, a participant's accepted share comes back from iCloud:
            // reconnect automatically if the user has no library of their own.
            let shared = LibraryLocation(zoneName: zoneName, ownerName: ownerName)
            if activeLocation.isOwn, activeLocation != shared, (await engine?.countOwnRecipes() ?? 0) == 0 {
                setActiveLocation(shared)
                await refreshRole()
            }
        case .sharedZoneRemoved(let zoneName, let ownerName):
            if activeLocation == LibraryLocation(zoneName: zoneName, ownerName: ownerName) {
                setActiveLocation(.own)
                notice = "You no longer have access to the shared recipe library. Your own recipes are still here."
                errors.report(AppError.sync(notice ?? ""))
                await refreshRole()
            }
        case .conflictCopyCreated(let title):
            notice = "The same recipe was edited on two iPhones at once. Both versions were kept; the other one is “\(title)”."
        }
    }

    private static func topViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard var top = scenes.flatMap(\.windows).first(where: \.isKeyWindow)?.rootViewController else { return nil }
        while let presented = top.presentedViewController { top = presented }
        return top
    }
}

/// UICloudSharingController keeps a weak delegate; the service retains this object.
private final class SharingDelegate: NSObject, UICloudSharingControllerDelegate {
    let onChange: () -> Void
    let onError: (Error) -> Void

    init(onChange: @escaping () -> Void, onError: @escaping (Error) -> Void) {
        self.onChange = onChange
        self.onError = onError
    }

    func cloudSharingController(_ csc: UICloudSharingController, failedToSaveShareWithError error: Error) {
        onError(error)
    }

    func itemTitle(for csc: UICloudSharingController) -> String? {
        "NutiFit Recipe Library"
    }

    func cloudSharingControllerDidSaveShare(_ csc: UICloudSharingController) {
        onChange()
    }

    func cloudSharingControllerDidStopSharing(_ csc: UICloudSharingController) {
        onChange()
    }
}
