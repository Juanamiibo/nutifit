#if canImport(SwiftData)
import Foundation
import SwiftData
import NutriFitCore

/// What a sync did, to show the user.
public struct SyncReport: Sendable, Equatable {
    public var imported = 0
    public var updated = 0
    public var exported = 0
    public var deleted = 0
    /// Recipes changed on both iPhones: waiting for the user's choice.
    public var conflicts: [String] = []
    /// Recipes deleted on the other iPhone but edited here: kept and shared again.
    public var keptEdits: [String] = []
    /// Files in the folder that could not be read.
    public var unreadableFiles = 0
    /// Recipe files in the folder that iCloud Drive has not downloaded to this
    /// iPhone yet: their download was requested and they are read at a later sync.
    public var pendingDownloads = 0
    /// Recipe files found in the folder (to tell an empty folder from a sync problem).
    public var filesInFolder = 0

    public init() {}
}

/// Synchronises the shared recipe library with a folder (an iCloud Drive folder
/// shared between the two Apple accounts). One JSON file per recipe.
///
/// Only library recipes are read or written: the private store (profiles,
/// diary, water) is never touched by this type.
@MainActor
public struct SharedLibrarySync {
    private let context: ModelContext
    private let folder: URL
    private let deviceID: String

    /// - Parameters:
    ///   - folder: the shared folder, already accessible (security scope started).
    ///   - deviceID: stable identifier of this iPhone for version vectors.
    public init(context: ModelContext, folder: URL, deviceID: String) {
        self.context = context
        self.folder = folder
        self.deviceID = deviceID
    }

    public func run() throws -> SyncReport {
        var report = SyncReport()
        let folderContents = try readFolder()
        let remote = folderContents.recipes
        let pending = folderContents.pending
        report.unreadableFiles = folderContents.unreadable
        report.pendingDownloads = pending.count
        report.filesInFolder = folderContents.files
        let remoteByID = Dictionary(remote.map { ($0.id, $0) }, uniquingKeysWith: { a, b in a.version.compare(with: b.version) == .older ? b : a })

        let recipes = try context.fetchOrThrow(FetchDescriptor<Recipe>(), "read the recipes")
        let tombstones = try context.fetchOrThrow(FetchDescriptor<DeletedRecipe>(), "read the recipes")
        let recipesByID = Dictionary(recipes.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let tombstonesByID = Dictionary(tombstones.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })

        // Recipes already waiting for a decision are left alone (their stored
        // remote version is refreshed if the other iPhone changed it again).
        var local: [LocalSyncState] = []
        for recipe in recipes {
            // Its file in the folder is still downloading: its version is unknown, so
            // writing now could overwrite the other iPhone's changes. Next sync.
            if pending.contains(recipe.id) { continue }
            if recipe.syncConflictJSON != nil {
                if let theirs = remoteByID[recipe.id], let pending = recipe.syncConflict,
                   theirs.version.compare(with: pending.version) == .newer {
                    recipe.syncConflictJSON = try? theirs.encoded()
                }
                report.conflicts.append(recipe.title)
                continue
            }
            local.append(LocalSyncState(id: recipe.id, base: recipe.syncBase, changed: recipe.syncChanged))
        }
        for tombstone in tombstones where recipesByID[tombstone.id] == nil && !pending.contains(tombstone.id) {
            local.append(LocalSyncState(id: tombstone.id, base: tombstone.syncBase, changed: true, deleted: true))
        }

        for action in SyncPlanner.plan(local: local, remote: remote) {
            switch action {
            case .importRemote(let id):
                guard let theirs = remoteByID[id] else { continue }
                let recipe = Recipe(id: id)
                context.insert(recipe)
                apply(theirs, to: recipe)
                report.imported += 1
            case .applyRemote(let id):
                guard let theirs = remoteByID[id] else { continue }
                if let tombstone = tombstonesByID[id] { context.delete(tombstone) }
                let recipe = recipesByID[id] ?? {
                    let recipe = Recipe(id: id)
                    context.insert(recipe)
                    return recipe
                }()
                apply(theirs, to: recipe)
                report.updated += 1
            case .export(let id):
                guard let recipe = recipesByID[id] else { continue }
                let version = (recipe.syncBase ?? VersionVector()).incremented(by: deviceID)
                try write(shared(recipe, version: version))
                recipe.syncBaseJSON = try? JSONEncoder().encode(version)
                recipe.syncChanged = false
                report.exported += 1
            case .deleteLocal(let id):
                if let recipe = recipesByID[id] { context.delete(recipe) }
                report.deleted += 1
            case .exportDeletion(let id):
                guard let tombstone = tombstonesByID[id] else { continue }
                let version = (tombstone.syncBase ?? VersionVector()).incremented(by: deviceID)
                try write(SharedRecipe(id: id, version: version, modifiedAt: Date(), modifiedBy: deviceID, deleted: true))
                context.delete(tombstone)
                report.exported += 1
            case .conflict(let id):
                guard let recipe = recipesByID[id], let theirs = remoteByID[id] else { continue }
                recipe.syncConflictJSON = try? theirs.encoded()
                report.conflicts.append(recipe.title)
            case .keepEditedDeletedElsewhere(let id):
                guard let recipe = recipesByID[id], let theirs = remoteByID[id] else { continue }
                let version = theirs.version.merged(with: recipe.syncBase ?? VersionVector()).incremented(by: deviceID)
                try write(shared(recipe, version: version))
                recipe.syncBaseJSON = try? JSONEncoder().encode(version)
                recipe.syncChanged = false
                report.keptEdits.append(recipe.title)
            }
        }
        try context.saveOrRollback("save the shared recipes")
        return report
    }

    /// Resolves a conflict: keep this iPhone's version (shared at the next sync)
    /// or take the other iPhone's version.
    public func resolveConflict(_ recipe: Recipe, keepThisIPhone: Bool) throws {
        guard let theirs = recipe.syncConflict else { return }
        if keepThisIPhone {
            // Based on their version, so the next export includes both histories.
            recipe.syncBaseJSON = try? JSONEncoder().encode(theirs.version.merged(with: recipe.syncBase ?? VersionVector()))
            recipe.syncChanged = true
        } else {
            apply(theirs, to: recipe)
        }
        recipe.syncConflictJSON = nil
        try context.saveOrRollback("resolve the conflict")
    }

    // MARK: Mapping

    private func shared(_ recipe: Recipe, version: VersionVector) -> SharedRecipe {
        SharedRecipe(
            id: recipe.id,
            version: version,
            modifiedAt: recipe.updatedAt,
            modifiedBy: deviceID,
            title: recipe.title,
            summary: recipe.summary,
            meals: MealTags.sorted(recipe.meals).map(\.rawValue),
            servings: recipe.servings,
            prepMinutes: recipe.prepMinutes,
            prepMethod: recipe.prepMethodRaw,
            ingredients: recipe.sortedIngredients.map {
                SharedIngredient(quantity: $0.quantity, unit: $0.unit, name: $0.name, food: $0.food)
            },
            instructions: recipe.instructions,
            nutrition: recipe.nutrition,
            nutritionSource: recipe.nutritionSourceRaw,
            calculationStatus: recipe.calculationStatusRaw,
            source: recipe.source,
            notes: recipe.notes,
            isFavorite: recipe.isFavorite,
            imageData: recipe.imageData
        )
    }

    /// Replaces the recipe's content with the shared version (marked as synced).
    private func apply(_ theirs: SharedRecipe, to recipe: Recipe) {
        recipe.title = theirs.title
        recipe.summary = theirs.summary
        recipe.mealTagsRaw = MealTags.encode(Set(theirs.meals.compactMap(MealType.init(rawValue:))))
        recipe.fieldsVersion = Recipe.currentFieldsVersion
        recipe.servings = theirs.servings
        recipe.prepMinutes = theirs.prepMinutes
        recipe.prepMethodRaw = theirs.prepMethod
        recipe.instructions = theirs.instructions
        recipe.energyKcal = theirs.nutrition?.values.energyKcal
        recipe.protein = theirs.nutrition?.values.protein
        recipe.carbohydrates = theirs.nutrition?.values.carbohydrates
        recipe.fat = theirs.nutrition?.values.fat
        recipe.nutritionBasisRaw = (theirs.nutrition?.basis ?? .perServing).rawValue
        recipe.nutritionSourceRaw = theirs.nutritionSource
        recipe.calculationStatusRaw = theirs.calculationStatus
        recipe.source = theirs.source
        recipe.notes = theirs.notes
        recipe.isFavorite = theirs.isFavorite
        recipe.imageData = theirs.imageData
        recipe.updatedAt = theirs.modifiedAt
        for old in recipe.ingredients ?? [] {
            context.delete(old)
        }
        let ingredients = theirs.ingredients.enumerated().map { position, item in
            let ingredient = RecipeIngredient(line: IngredientLine(quantity: item.quantity, unit: item.unit, name: item.name), position: position)
            ingredient.foodJSON = try? item.food?.encoded()
            return ingredient
        }
        for ingredient in ingredients {
            context.insert(ingredient)
        }
        recipe.ingredients = ingredients
        recipe.syncBaseJSON = try? JSONEncoder().encode(theirs.version)
        recipe.syncChanged = false
    }

    // MARK: Files

    /// The recipe files of the folder. Files iCloud Drive has not downloaded yet
    /// (listed as ".recipe-….json.icloud", or not downloaded) are not read now —
    /// reading them would block until the download ends — but their download is
    /// requested and their IDs are returned in `pending`.
    private func readFolder() throws -> (recipes: [SharedRecipe], unreadable: Int, pending: Set<UUID>, files: Int) {
        let names: [String]
        do {
            names = try FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false))
        } catch {
            throw NutriFitError(error, operation: "open the shared folder")
        }
        var recipes: [SharedRecipe] = []
        var unreadable = 0
        var pending = Set<UUID>()
        var files = 0
        for listedName in names {
            let isPlaceholder = listedName.hasPrefix(".") && listedName.hasSuffix(".icloud")
            let name = isPlaceholder ? String(listedName.dropFirst().dropLast(".icloud".count)) : listedName
            guard let id = SharedRecipe.id(fromFileName: name) else { continue }
            files += 1
            let url = folder.appending(path: name, directoryHint: .notDirectory)
            let status = try? url.resourceValues(forKeys: [.ubiquitousItemDownloadingStatusKey]).ubiquitousItemDownloadingStatus
            if isPlaceholder || status == .notDownloaded {
                try? FileManager.default.startDownloadingUbiquitousItem(at: url)
                pending.insert(id)
                continue
            }
            var coordinationError: NSError?
            var data: Data?
            NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &coordinationError) { readURL in
                data = try? Data(contentsOf: readURL)
            }
            if let data, let recipe = try? SharedRecipe.decoded(from: data) {
                recipes.append(recipe)
            } else {
                unreadable += 1
            }
        }
        return (recipes, unreadable, pending, files)
    }

    private func write(_ recipe: SharedRecipe) throws {
        let url = folder.appending(path: SharedRecipe.fileName(for: recipe.id), directoryHint: .notDirectory)
        let data = try recipe.encoded()
        var coordinationError: NSError?
        var writeError: Error?
        NSFileCoordinator().coordinate(writingItemAt: url, options: .forReplacing, error: &coordinationError) { writeURL in
            do {
                try data.write(to: writeURL, options: .atomic)
            } catch {
                writeError = error
            }
        }
        if let error = coordinationError ?? writeError {
            throw NutriFitError(error, operation: "write to the shared folder")
        }
    }
}
#endif
