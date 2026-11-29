import Foundation
import CloudKit
import SwiftData
import os

/// Messages from the background sync actor to the main-actor `LibrarySyncService`.
enum LibrarySyncEvent: Sendable {
    case syncing
    case synced(Date)
    case failed(String)
    case accountChanged
    case sharedZoneAvailable(zoneName: String, ownerName: String)
    case sharedZoneRemoved(zoneName: String, ownerName: String)
    case conflictCopyCreated(title: String)
}

extension LibraryLocation {
    init(zoneID: CKRecordZone.ID) {
        self.init(zoneName: zoneID.zoneName, ownerName: zoneID.ownerName)
    }

    var zoneID: CKRecordZone.ID {
        CKRecordZone.ID(zoneName: zoneName, ownerName: isOwn ? CKCurrentUserDefaultName : ownerName)
    }
}

/// Synchronises the recipe library with CloudKit using `CKSyncEngine`.
///
/// * **Owner** — recipes live in the zone `RecipeLibrary` of the user's *private*
///   database (library container). Sharing creates a zone-wide `CKShare`, so every
///   recipe in that zone (present and future) is visible to the participant.
/// * **Participant** — after accepting the share, the owner's zone appears in the
///   participant's *shared* database. A second engine syncs it.
///
/// Only `Recipe` records are ever written. Diaries, goals and other private data
/// live in a different store and a different CloudKit container.
///
/// Offline: CKSyncEngine persists its queue of pending changes (`stateSerialization`)
/// and sends them when the network returns. `Recipe.needsUpload` is a second safety net
/// that re-queues unsent edits at launch.
actor LibrarySyncEngine: ModelActor {
    nonisolated let modelExecutor: any ModelExecutor
    nonisolated let modelContainer: ModelContainer

    static let recordType: CKRecord.RecordType = "Recipe"
    static let ownZoneID = CKRecordZone.ID(zoneName: LibraryLocation.defaultZoneName, ownerName: CKCurrentUserDefaultName)

    private let cloudContainer: CKContainer
    private let installationID: String
    private let onEvent: @Sendable (LibrarySyncEvent) async -> Void
    private var privateEngine: CKSyncEngine?
    private var sharedEngine: CKSyncEngine?
    private let logger = Logger(subsystem: "NutiFit", category: "LibrarySync")

    init(modelContainer: ModelContainer, cloudContainer: CKContainer, installationID: String,
         onEvent: @escaping @Sendable (LibrarySyncEvent) async -> Void) {
        self.modelContainer = modelContainer
        self.modelExecutor = DefaultSerialModelExecutor(modelContext: ModelContext(modelContainer))
        self.cloudContainer = cloudContainer
        self.installationID = installationID
        self.onEvent = onEvent
    }

    // MARK: - Lifecycle

    func start() {
        guard privateEngine == nil else { return }
        privateEngine = CKSyncEngine(CKSyncEngine.Configuration(
            database: cloudContainer.privateCloudDatabase,
            stateSerialization: loadState(.private),
            delegate: self
        ))
        sharedEngine = CKSyncEngine(CKSyncEngine.Configuration(
            database: cloudContainer.sharedCloudDatabase,
            stateSerialization: loadState(.shared),
            delegate: self
        ))
        // Idempotent: make sure our zone exists before the first recipe is sent.
        privateEngine?.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: Self.ownZoneID))])
        requeueUnsentRecipes()
    }

    func syncNow() async {
        for engine in [privateEngine, sharedEngine].compactMap({ $0 }) {
            do {
                try await engine.fetchChanges()
                try await engine.sendChanges()
            } catch {
                logger.error("Manual sync failed: \(error.localizedDescription, privacy: .public)")
                await onEvent(.failed(AppError.from(error).localizedDescription))
            }
        }
    }

    func fetchSharedChanges() async {
        start()   // idempotent; covers an invitation opened during launch
        do { try await sharedEngine?.fetchChanges() } catch {
            await onEvent(.failed(AppError.from(error).localizedDescription))
        }
    }

    // MARK: - Local changes → pending CloudKit changes

    func enqueueSave(id: UUID, location: LibraryLocation) {
        let recordID = CKRecord.ID(recordName: id.uuidString, zoneID: location.zoneID)
        engine(for: location)?.state.add(pendingRecordZoneChanges: [.saveRecord(recordID)])
    }

    func enqueueDelete(id: UUID, location: LibraryLocation) {
        let recordID = CKRecord.ID(recordName: id.uuidString, zoneID: location.zoneID)
        engine(for: location)?.state.remove(pendingRecordZoneChanges: [.saveRecord(recordID)])
        engine(for: location)?.state.add(pendingRecordZoneChanges: [.deleteRecord(recordID)])
    }

    /// Moves the user's own recipes into the shared zone they joined (on request).
    func moveOwnRecipes(to location: LibraryLocation) {
        guard !location.isOwn else { return }
        for recipe in recipes(inZone: LibraryLocation.own) {
            enqueueDelete(id: recipe.id, location: .own)
            recipe.zoneName = location.zoneName
            recipe.zoneOwnerName = location.ownerName
            recipe.systemFieldsData = nil
            recipe.needsUpload = true
            enqueueSave(id: recipe.id, location: location)
        }
        save()
    }

    func countOwnRecipes() -> Int {
        recipes(inZone: .own).count
    }

    func removeLocalRecipes(in location: LibraryLocation) {
        for recipe in recipes(inZone: location) {
            modelContext.delete(recipe)
        }
        save()
    }

    // MARK: - Helpers

    private func engine(for location: LibraryLocation) -> CKSyncEngine? {
        location.isOwn ? privateEngine : sharedEngine
    }

    private func requeueUnsentRecipes() {
        let descriptor = FetchDescriptor<Recipe>(predicate: #Predicate { $0.needsUpload == true })
        for recipe in (try? modelContext.fetch(descriptor)) ?? [] {
            enqueueSave(id: recipe.id, location: location(of: recipe))
        }
    }

    private func location(of recipe: Recipe) -> LibraryLocation {
        LibraryLocation(zoneName: recipe.zoneName ?? LibraryLocation.defaultZoneName,
                        ownerName: recipe.zoneOwnerName ?? LibraryLocation.currentUserOwnerName)
    }

    private func recipe(id: UUID) -> Recipe? {
        var descriptor = FetchDescriptor<Recipe>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try? modelContext.fetch(descriptor).first
    }

    /// The local recipe for a record, only if it still lives in that record's zone
    /// (a recipe moved to the shared zone must not answer for its old own-zone record).
    private func recipe(for recordID: CKRecord.ID) -> Recipe? {
        guard let recipe = UUID(uuidString: recordID.recordName).flatMap(recipe(id:)),
              location(of: recipe).zoneID == recordID.zoneID else { return nil }
        return recipe
    }

    private func recipes(inZone location: LibraryLocation) -> [Recipe] {
        let zoneName = location.zoneName
        let ownerName = location.ownerName
        let descriptor = FetchDescriptor<Recipe>(predicate: #Predicate { $0.zoneName == zoneName && $0.zoneOwnerName == ownerName })
        return (try? modelContext.fetch(descriptor)) ?? []
    }

    private func allRecipes(own: Bool) -> [Recipe] {
        let all = (try? modelContext.fetch(FetchDescriptor<Recipe>())) ?? []
        return all.filter { location(of: $0).isOwn == own }
    }

    private func save() {
        do {
            if modelContext.hasChanges { try modelContext.save() }
        } catch {
            logger.error("Saving synced recipes failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    // MARK: - State persistence

    private func stateURL(_ scope: CKDatabase.Scope) -> URL {
        let directory = ModelContainerFactory.storeDirectory().appending(path: "Sync", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory.appending(path: scope == .shared ? "shared-engine.json" : "private-engine.json")
    }

    private func loadState(_ scope: CKDatabase.Scope) -> CKSyncEngine.State.Serialization? {
        guard let data = try? Data(contentsOf: stateURL(scope)) else { return nil }
        return try? JSONDecoder().decode(CKSyncEngine.State.Serialization.self, from: data)
    }

    private func saveState(_ state: CKSyncEngine.State.Serialization, scope: CKDatabase.Scope) {
        do {
            let data = try JSONEncoder().encode(state)
            try data.write(to: stateURL(scope), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        } catch {
            logger.error("Saving sync state failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    // MARK: - Record mapping

    private func makeRecord(for recipe: Recipe, recordID: CKRecord.ID) -> CKRecord? {
        let record: CKRecord
        if let data = recipe.systemFieldsData, let restored = Self.decodeSystemFields(data), restored.recordID == recordID {
            record = restored
        } else {
            record = CKRecord(recordType: Self.recordType, recordID: recordID)
        }
        let payload = RecipeSyncPayload(content: recipe.content, modifiedAt: recipe.modifiedAt, modifiedBy: recipe.lastModifiedBy)
        guard let data = try? payload.encoded() else { return nil }
        // End-to-end encrypted fields: not even readable in the CloudKit dashboard.
        record.encryptedValues["payload"] = data
        record.encryptedValues["title"] = recipe.title
        record["schemaVersion"] = RecipeSyncPayload.currentSchemaVersion
        return record
    }

    static func encodeSystemFields(_ record: CKRecord) -> Data {
        let coder = NSKeyedArchiver(requiringSecureCoding: true)
        record.encodeSystemFields(with: coder)
        coder.finishEncoding()
        return coder.encodedData
    }

    static func decodeSystemFields(_ data: Data) -> CKRecord? {
        guard let coder = try? NSKeyedUnarchiver(forReadingFrom: data) else { return nil }
        coder.requiresSecureCoding = true
        defer { coder.finishDecoding() }
        return CKRecord(coder: coder)
    }

    static func payload(from record: CKRecord) -> RecipeSyncPayload? {
        guard record.recordType == recordType, let data = record.encryptedValues["payload"] as? Data else { return nil }
        return try? RecipeSyncPayload.decode(data)
    }

    // MARK: - Applying server records

    /// Applies a record from the server. If the local copy has unsent edits, the
    /// conflict is resolved deterministically and the losing version is kept as a copy.
    /// - Returns: true if the local version still has to be uploaded.
    @discardableResult
    private func applyServerRecord(_ record: CKRecord) async -> Bool {
        guard let id = UUID(uuidString: record.recordID.recordName),
              let payload = Self.payload(from: record) else {
            logger.error("Ignoring unreadable record \(record.recordID.recordName, privacy: .public)")
            return false
        }
        let location = LibraryLocation(zoneID: record.recordID.zoneID)

        guard let local = recipe(id: id) else {
            let recipe = Recipe(id: id, content: payload.content, modifiedAt: payload.modifiedAt, modifiedBy: payload.modifiedBy)
            recipe.zoneName = location.zoneName
            recipe.zoneOwnerName = location.ownerName
            recipe.systemFieldsData = Self.encodeSystemFields(record)
            recipe.needsUpload = false
            modelContext.insert(recipe)
            return false
        }

        local.systemFieldsData = Self.encodeSystemFields(record)
        local.zoneName = location.zoneName
        local.zoneOwnerName = location.ownerName

        guard local.needsUpload else {
            local.apply(payload.content, modifiedAt: payload.modifiedAt, modifiedBy: payload.modifiedBy)
            return false
        }

        // Our own earlier version coming back: keep the newer local edit, no copy needed.
        if payload.modifiedBy == installationID {
            return true
        }

        let localPayload = RecipeSyncPayload(content: local.content, modifiedAt: local.modifiedAt, modifiedBy: local.lastModifiedBy)
        let resolution = RecipeConflictResolver.resolve(local: localPayload, server: payload)
        if !resolution.localWins {
            local.apply(resolution.winner.content, modifiedAt: resolution.winner.modifiedAt, modifiedBy: resolution.winner.modifiedBy)
            local.needsUpload = false
        }
        if let copy = resolution.preservedCopy {
            let duplicate = Recipe(content: copy, modifiedBy: installationID)
            duplicate.zoneName = location.zoneName
            duplicate.zoneOwnerName = location.ownerName
            duplicate.needsUpload = true
            modelContext.insert(duplicate)
            enqueueSave(id: duplicate.id, location: location)
            await onEvent(.conflictCopyCreated(title: copy.title))
        }
        return resolution.localWins
    }

    private func handleAccountChange(_ change: CKSyncEngine.Event.AccountChange, scope: CKDatabase.Scope) {
        switch change.changeType {
        case .signIn:
            // Upload everything we have for this database (first sign-in or re-sign-in).
            if scope == .private {
                privateEngine?.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: Self.ownZoneID))])
            }
            for recipe in allRecipes(own: scope == .private) {
                recipe.needsUpload = true
                enqueueSave(id: recipe.id, location: location(of: recipe))
            }
        case .signOut, .switchAccounts:
            if scope == .shared {
                // Recipes shared with the previous account are no longer accessible.
                for recipe in allRecipes(own: false) { modelContext.delete(recipe) }
            } else {
                // Keep the user's own recipes locally and queue them for the (new) account.
                // After a switch there is no separate sign-in event, so enqueue now.
                for recipe in allRecipes(own: true) {
                    recipe.systemFieldsData = nil
                    recipe.needsUpload = true
                    enqueueSave(id: recipe.id, location: location(of: recipe))
                }
                privateEngine?.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: Self.ownZoneID))])
            }
        @unknown default:
            break
        }
        save()
    }
}

// MARK: - CKSyncEngineDelegate

extension LibrarySyncEngine: CKSyncEngineDelegate {

    func handleEvent(_ event: CKSyncEngine.Event, syncEngine: CKSyncEngine) async {
        let scope = syncEngine.database.databaseScope
        switch event {
        case .stateUpdate(let update):
            saveState(update.stateSerialization, scope: scope)

        case .accountChange(let change):
            handleAccountChange(change, scope: scope)
            await onEvent(.accountChanged)

        case .fetchedDatabaseChanges(let changes):
            for deletion in changes.deletions {
                let location = LibraryLocation(zoneID: deletion.zoneID)
                if scope == .private, deletion.reason == .encryptedDataReset {
                    // iCloud Keychain was reset: re-upload our copy of everything.
                    for recipe in recipes(inZone: location) {
                        recipe.systemFieldsData = nil
                        recipe.needsUpload = true
                        enqueueSave(id: recipe.id, location: location)
                    }
                    privateEngine?.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: deletion.zoneID))])
                } else {
                    removeLocalRecipes(in: location)
                    if scope == .shared {
                        await onEvent(.sharedZoneRemoved(zoneName: location.zoneName, ownerName: location.ownerName))
                    }
                }
            }
            if scope == .shared {
                for modification in changes.modifications {
                    await onEvent(.sharedZoneAvailable(zoneName: modification.zoneID.zoneName, ownerName: modification.zoneID.ownerName))
                }
            }
            save()

        case .fetchedRecordZoneChanges(let changes):
            for modification in changes.modifications {
                await applyServerRecord(modification.record)
            }
            for deletion in changes.deletions where deletion.recordType == Self.recordType {
                if let recipe = recipe(for: deletion.recordID) {
                    modelContext.delete(recipe)
                }
            }
            save()

        case .sentRecordZoneChanges(let sent):
            await handleSentChanges(sent, syncEngine: syncEngine)

        case .sentDatabaseChanges(let sent):
            for failure in sent.failedZoneSaves {
                logger.error("Zone save failed: \(failure.error.localizedDescription, privacy: .public)")
            }

        case .willFetchChanges, .willSendChanges:
            await onEvent(.syncing)

        case .didFetchChanges, .didSendChanges:
            await onEvent(.synced(Date()))

        case .willFetchRecordZoneChanges, .didFetchRecordZoneChanges:
            break

        @unknown default:
            logger.info("Unknown CKSyncEngine event")
        }
    }

    func nextRecordZoneChangeBatch(_ context: CKSyncEngine.SendChangesContext, syncEngine: CKSyncEngine) async -> CKSyncEngine.RecordZoneChangeBatch? {
        let scope = context.options.scope
        let changes = syncEngine.state.pendingRecordZoneChanges.filter { scope.contains($0) }
        guard !changes.isEmpty else { return nil }

        // Build the records up front (actor-isolated), then hand them to the batch.
        var records: [CKRecord.ID: CKRecord] = [:]
        var obsolete: [CKSyncEngine.PendingRecordZoneChange] = []
        for change in changes {
            guard case .saveRecord(let recordID) = change else { continue }
            if let recipe = recipe(for: recordID), let record = makeRecord(for: recipe, recordID: recordID) {
                records[recordID] = record
            } else {
                obsolete.append(change)   // deleted locally since it was queued
            }
        }
        if !obsolete.isEmpty {
            syncEngine.state.remove(pendingRecordZoneChanges: obsolete)
        }
        let remaining = changes.filter { !obsolete.contains($0) }
        guard !remaining.isEmpty else { return nil }
        let prepared = records
        return await CKSyncEngine.RecordZoneChangeBatch(pendingChanges: remaining) { recordID in
            prepared[recordID]
        }
    }

    private func handleSentChanges(_ sent: CKSyncEngine.Event.SentRecordZoneChanges, syncEngine: CKSyncEngine) async {
        for record in sent.savedRecords {
            guard let recipe = recipe(for: record.recordID) else { continue }
            recipe.systemFieldsData = Self.encodeSystemFields(record)
            // Only clear the flag if no newer edit happened while sending.
            if let payload = Self.payload(from: record), payload.modifiedAt == recipe.modifiedAt {
                recipe.needsUpload = false
            }
        }

        var retrySaves: [CKSyncEngine.PendingRecordZoneChange] = []
        var databaseChanges: [CKSyncEngine.PendingDatabaseChange] = []
        for failure in sent.failedRecordSaves {
            let recordID = failure.record.recordID
            switch failure.error.code {
            case .serverRecordChanged:
                // Someone else changed it first. Merge, then re-send if our version won.
                if let serverRecord = failure.error.serverRecord, await applyServerRecord(serverRecord) {
                    retrySaves.append(.saveRecord(recordID))
                }

            case .zoneNotFound:
                if syncEngine.database.databaseScope == .private {
                    databaseChanges.append(.saveZone(CKRecordZone(zoneID: recordID.zoneID)))
                    recipe(for: recordID)?.systemFieldsData = nil
                    retrySaves.append(.saveRecord(recordID))
                } else {
                    // The shared library was removed by its owner.
                    let location = LibraryLocation(zoneID: recordID.zoneID)
                    removeLocalRecipes(in: location)
                    await onEvent(.sharedZoneRemoved(zoneName: location.zoneName, ownerName: location.ownerName))
                }

            case .unknownItem:
                // Deleted on the server while edited here: the edit wins and recreates it.
                recipe(for: recordID)?.systemFieldsData = nil
                retrySaves.append(.saveRecord(recordID))

            case .networkFailure, .networkUnavailable, .zoneBusy, .serviceUnavailable,
                 .notAuthenticated, .operationCancelled, .requestRateLimited:
                // Transient: CKSyncEngine retries automatically.
                break

            case .permissionFailure:
                await onEvent(.failed("You don’t have permission to change recipes in this shared library. Ask the owner for “Can make changes” access."))

            case .quotaExceeded:
                await onEvent(.failed("iCloud storage is full. Recipes are kept on this iPhone and will sync when space is available."))

            default:
                logger.error("Recipe save failed: \(failure.error.localizedDescription, privacy: .public)")
                await onEvent(.failed(failure.error.localizedDescription))
            }
        }
        for (recordID, error) in sent.failedRecordDeletes {
            logger.error("Delete of \(recordID.recordName, privacy: .public) failed: \(error.localizedDescription, privacy: .public)")
        }
        if !databaseChanges.isEmpty { syncEngine.state.add(pendingDatabaseChanges: databaseChanges) }
        if !retrySaves.isEmpty { syncEngine.state.add(pendingRecordZoneChanges: retrySaves) }
        save()
    }
}
