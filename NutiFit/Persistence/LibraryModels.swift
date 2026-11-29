import Foundation
import SwiftData

// MARK: - Library store
//
// Everything in this file lives in the LIBRARY store (`Library.store`). Recipes are
// synchronised by `SharedLibrarySyncEngine` with a shared iCloud Drive folder. Each
// recipe carries a version vector so the two iPhones can merge edits safely.

@Model
final class Recipe {
    var id: UUID = UUID()
    var title: String = ""
    /// JSON-encoded `RecipeContent` — the single source of truth for the recipe.
    var contentData: Data = Data()
    var createdAt: Date = Date()
    /// Time of the last edit (from whichever iPhone made it).
    var modifiedAt: Date = Date()
    var lastModifiedBy: String = ""
    /// JSON-encoded `VersionVector`.
    var vectorData: Data = Data()

    // Denormalised values for fast lists and filters (recomputed on every change).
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

    init(version: RecipeVersion) {
        self.id = version.id
        self.createdAt = Date()
        apply(version)
    }

    var content: RecipeContent {
        (try? CoreJSON.decode(RecipeContent.self, from: contentData)) ?? RecipeContent(title: title)
    }

    var vector: VersionVector {
        (try? CoreJSON.decode(VersionVector.self, from: vectorData)) ?? VersionVector()
    }

    /// The recipe as a library version (what is written to the shared folder).
    var version: RecipeVersion {
        RecipeVersion(id: id, content: content, vector: vector, modifiedAt: modifiedAt, modifiedBy: lastModifiedBy)
    }

    /// Replaces content and version metadata, refreshing every cached column.
    /// `version.content` must not be nil (deletions are tombstones).
    func apply(_ version: RecipeVersion) {
        let content = version.content ?? RecipeContent(title: title)
        contentData = (try? CoreJSON.encode(content)) ?? Data()
        vectorData = (try? CoreJSON.encode(version.vector)) ?? Data()
        title = content.title
        modifiedAt = version.modifiedAt
        lastModifiedBy = version.modifiedBy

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
}

/// Remembers that a recipe was deleted (and which version was deleted), so the
/// deletion reaches the other iPhone and an older copy can't bring it back.
@Model
final class RecipeTombstone {
    var recipeID: UUID = UUID()
    var versionData: Data = Data()

    init(version: RecipeVersion) {
        self.recipeID = version.id
        self.versionData = (try? CoreJSON.encode(version)) ?? Data()
    }

    var version: RecipeVersion? { try? CoreJSON.decode(RecipeVersion.self, from: versionData) }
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
