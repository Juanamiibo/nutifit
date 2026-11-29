import Foundation
import SwiftData

// MARK: - Library store
//
// Everything in this file lives in the LIBRARY store (`Library.store`), which is
// local-only for SwiftData (`cloudKitDatabase: .none`). Recipes are synchronised by
// `LibrarySyncEngine` (CKSyncEngine) into a dedicated record zone that can be shared
// with another Apple ID through a zone-wide CKShare.

@Model
final class Recipe {
    var id: UUID = UUID()
    var title: String = ""
    /// JSON-encoded `RecipeContent` — the single source of truth for the recipe.
    var contentData: Data = Data()
    var createdAt: Date = Date()
    /// Time of the last user edit (used for conflict resolution).
    var modifiedAt: Date = Date()
    var lastModifiedBy: String = ""

    // Denormalised values for fast lists and filters (recomputed on every save).
    var kcalPerServing: Double?
    var proteinPerServing: Double?
    var carbsPerServing: Double?
    var fatPerServing: Double?
    var statusRaw: String = NutritionStatus.partial.rawValue
    var isManualNutrition: Bool = false
    var prepMinutes: Int?
    var servings: Double?
    var categoriesRaw: [String] = []
    var mealTypesRaw: [String] = []
    var sourcePlatformRaw: String = SourcePlatform.manual.rawValue
    var ingredientNames: [String] = []
    var searchText: String = ""

    // CloudKit sync metadata.
    /// Record zone holding the recipe. `nil` until first assigned.
    var zoneName: String?
    /// `CKCurrentUserDefaultName` for the user's own zone, the owner's record name for a shared zone.
    var zoneOwnerName: String?
    /// Archived CKRecord system fields (record change tag) from the last successful sync.
    var systemFieldsData: Data?
    var needsUpload: Bool = false

    init(id: UUID = UUID(), content: RecipeContent, modifiedAt: Date = Date(), modifiedBy: String) {
        self.id = id
        self.createdAt = Date()
        apply(content, modifiedAt: modifiedAt, modifiedBy: modifiedBy)
    }

    var content: RecipeContent {
        (try? CoreJSON.decode(RecipeContent.self, from: contentData)) ?? RecipeContent(title: title)
    }

    /// Replaces the content and refreshes every cached column.
    func apply(_ content: RecipeContent, modifiedAt: Date, modifiedBy: String) {
        contentData = (try? CoreJSON.encode(content)) ?? Data()
        title = content.title
        self.modifiedAt = modifiedAt
        lastModifiedBy = modifiedBy

        let nutrition = NutritionEngine.effective(content)
        kcalPerServing = nutrition.perServing?.energyKcal
        proteinPerServing = nutrition.perServing?.protein
        carbsPerServing = nutrition.perServing?.carbohydrates
        fatPerServing = nutrition.perServing?.fat
        statusRaw = nutrition.status.rawValue
        isManualNutrition = nutrition.isManual
        prepMinutes = content.prepMinutes
        servings = content.servings
        categoriesRaw = content.categories.map(\.rawValue)
        mealTypesRaw = content.mealTypes.map(\.rawValue)
        sourcePlatformRaw = content.source.platform.rawValue
        ingredientNames = content.ingredients.map(\.name)
        searchText = TextNormalizer.normalize(([content.title, content.summary] + ingredientNames).joined(separator: " "))
    }

    var status: NutritionStatus { NutritionStatus(rawValue: statusRaw) ?? .partial }
    var categories: Set<RecipeCategory> { Set(categoriesRaw.compactMap(RecipeCategory.init(rawValue:))) }
    var mealTypes: Set<MealType> { Set(mealTypesRaw.compactMap(MealType.init(rawValue:))) }
    var sourcePlatform: SourcePlatform { SourcePlatform(rawValue: sourcePlatformRaw) ?? .manual }

    var perServing: Macros? {
        guard let kcalPerServing, let proteinPerServing, let carbsPerServing, let fatPerServing else { return nil }
        return Macros(energyKcal: kcalPerServing, protein: proteinPerServing, carbohydrates: carbsPerServing, fat: fatPerServing)
    }

    var summary: RecipeSummary {
        RecipeSummary(perServing: perServing, prepMinutes: prepMinutes, categories: categories, mealTypes: mealTypes)
    }

    var fingerprint: RecipeFingerprint {
        RecipeFingerprint(id: id, title: title, ingredientNames: ingredientNames, sourceURL: content.source.url)
    }

    var isInSharedZone: Bool {
        guard let zoneOwnerName else { return false }
        return zoneOwnerName != LibraryLocation.currentUserOwnerName
    }
}

/// Local cache of foods fetched from Open Food Facts (re-fetchable, never synced).
@Model
final class CachedFood {
    var foodID: String = ""
    var name: String = ""
    var searchText: String = ""
    var foodData: Data = Data()
    var cachedAt: Date = Date()

    init(food: FoodItem) {
        self.foodID = food.id
        self.cachedAt = Date()
        update(food)
    }

    func update(_ food: FoodItem) {
        name = food.displayName
        searchText = TextNormalizer.normalize(food.displayName)
        foodData = (try? CoreJSON.encode(food)) ?? Data()
        cachedAt = Date()
    }

    var food: FoodItem? { try? CoreJSON.decode(FoodItem.self, from: foodData) }
}

/// Where new recipes are created: the user's own zone or a zone shared by someone else.
struct LibraryLocation: Codable, Hashable {
    /// Value of `CKCurrentUserDefaultName` ("__defaultOwner__"), duplicated here so
    /// persistence does not import CloudKit.
    static let currentUserOwnerName = "__defaultOwner__"
    static let defaultZoneName = "RecipeLibrary"

    var zoneName: String
    var ownerName: String

    static let own = LibraryLocation(zoneName: defaultZoneName, ownerName: currentUserOwnerName)

    var isOwn: Bool { ownerName == Self.currentUserOwnerName }
}
