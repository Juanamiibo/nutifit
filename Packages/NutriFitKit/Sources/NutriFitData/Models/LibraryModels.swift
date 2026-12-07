#if canImport(SwiftData)
import Foundation
import SwiftData
import NutriFitCore

// MARK: - Shared library store
//
// Models in this file live in the *library* store (Library.store). It is the only
// data that will ever be shared between the two Apple accounts (Phase 9).
// Nothing here may reference a profile.
//
// All properties have default values and there are no unique constraints, so the
// model stays compatible with CloudKit-backed storage.
//
// Schema rule (data is in real use from Phase 2 on): only *additive* changes —
// new properties with a default value or optional, or new models. Anything else
// requires a VersionedSchema migration plan.

@Model
public final class Recipe {
    /// Stable identifier, also used to match the recipe across devices.
    public var id: UUID = UUID()
    public var title: String = ""
    /// The recipe's description ("description" is reserved by Swift).
    public var summary: String = ""
    /// Legacy (before meal tags): `RecipeCategory.rawValue`. Read only by the migration.
    public var categoryRaw: String = RecipeCategory.meals.rawValue
    /// Legacy (before meal tags): `MealType.rawValue`. Read only by the migration.
    public var mealTypeRaw: String?
    /// Meal tags, for example "breakfast,dinner" (see `MealTags`).
    public var mealTagsRaw: String = ""
    /// Version of the recipe fields: 0 = saved before meal tags and methods.
    public var fieldsVersion: Int = 0
    public var servings: Int = 1
    public var prepMinutes: Int?
    /// `PrepMethod.rawValue` (Thermomix, Air Fryer, Oven...), or nil if not set.
    public var prepMethodRaw: String?
    public var instructions: String = ""
    /// Nutrition as entered; all four nil when unknown. See `RecipeNutrition`.
    public var energyKcal: Double?
    public var protein: Double?
    public var carbohydrates: Double?
    public var fat: Double?
    /// `NutritionBasis.rawValue` of the four values above.
    public var nutritionBasisRaw: String = NutritionBasis.perServing.rawValue
    /// `RecipeNutritionSource.rawValue`: typed by the user or copied from the calculation.
    public var nutritionSourceRaw: String = RecipeNutritionSource.manual.rawValue
    /// `CalculationStatus.rawValue` of the calculation the values were copied from.
    public var calculationStatusRaw: String?
    /// Original source: a link or a free-text reference.
    public var source: String = ""
    public var notes: String = ""
    public var isFavorite: Bool = false
    @Attribute(.externalStorage) public var imageData: Data?
    @Relationship(deleteRule: .cascade, inverse: \RecipeIngredient.recipe)
    public var ingredients: [RecipeIngredient]? = []
    public var createdAt: Date = Date()
    public var updatedAt: Date = Date()
    /// Shared library sync: version last written to or read from the shared folder
    /// (JSON of `VersionVector`; nil = never shared).
    public var syncBaseJSON: Data?
    /// Changed on this iPhone since the last sync (new recipes start changed).
    public var syncChanged: Bool = true
    /// The other iPhone's version when both changed this recipe (JSON of
    /// `SharedRecipe`); the user chooses which one to keep.
    public var syncConflictJSON: Data?

    /// Current version of the recipe fields.
    public static let currentFieldsVersion = 2

    public init(id: UUID = UUID(), title: String = "", createdAt: Date = Date()) {
        self.id = id
        self.title = title
        self.createdAt = createdAt
        self.updatedAt = createdAt
        self.fieldsVersion = Recipe.currentFieldsVersion
    }

    /// Records a change made on this iPhone (to be shared at the next sync).
    func markChanged() {
        updatedAt = Date()
        syncChanged = true
    }

    public var syncBase: VersionVector? {
        syncBaseJSON.flatMap { try? JSONDecoder().decode(VersionVector.self, from: $0) }
    }

    /// The other iPhone's version, when this recipe is in conflict.
    public var syncConflict: SharedRecipe? {
        syncConflictJSON.flatMap { try? SharedRecipe.decoded(from: $0) }
    }

    /// Meals this recipe is eaten at.
    public var meals: Set<MealType> {
        MealTags.decode(mealTagsRaw)
    }

    public var prepMethod: PrepMethod? {
        prepMethodRaw.flatMap(PrepMethod.init(rawValue:))
    }

    /// Disliked foods found in this recipe (ingredient names and matched foods).
    public func dislikedMatches(_ disliked: [String]) -> [String] {
        guard !disliked.isEmpty else { return [] }
        let texts = sortedIngredients.flatMap { ingredient -> [String] in
            [ingredient.name] + (ingredient.food.map { [$0.name] + $0.aliases } ?? [])
        }
        return FoodPreferences.matches(disliked: disliked, in: texts)
    }

    /// This recipe as a meal suggestion candidate, if it has nutrition data.
    public func suggestionCandidate(disliked: [String]) -> SuggestionCandidate? {
        guard let perServing = facts.nutritionPerServing else { return nil }
        return SuggestionCandidate(
            id: id,
            title: title,
            perServing: perServing,
            meals: meals,
            dislikedMatches: dislikedMatches(disliked)
        )
    }

    public var nutrition: RecipeNutrition? {
        guard let energyKcal, let protein, let carbohydrates, let fat else {
            return nil
        }
        return RecipeNutrition(
            values: Nutrients(energyKcal: energyKcal, protein: protein, carbohydrates: carbohydrates, fat: fat),
            basis: NutritionBasis(rawValue: nutritionBasisRaw) ?? .perServing
        )
    }

    public var nutritionSource: RecipeNutritionSource {
        RecipeNutritionSource(rawValue: nutritionSourceRaw) ?? .manual
    }

    /// Status of the applied calculation, when the values were calculated.
    public var appliedCalculationStatus: CalculationStatus? {
        guard nutritionSource == .calculated else { return nil }
        return calculationStatusRaw.flatMap(CalculationStatus.init(rawValue:))
    }

    /// Nutrition calculated now from the ingredients and their matched foods.
    /// Nil when the recipe has no ingredients. Never stored automatically.
    public var calculation: RecipeCalculation? {
        NutritionEngine.calculate(sortedIngredients.map { (line: $0.line, food: $0.food) })
    }

    /// Ingredients in the order they were written.
    public var sortedIngredients: [RecipeIngredient] {
        (ingredients ?? []).sorted { $0.position < $1.position }
    }

    public var ingredientLines: [IngredientLine] {
        sortedIngredients.map(\.line)
    }

    public var facts: RecipeFacts {
        RecipeFacts(
            id: id,
            title: title,
            summary: summary,
            ingredientNames: sortedIngredients.map(\.name),
            meals: meals,
            isFavorite: isFavorite,
            servings: servings,
            prepMinutes: prepMinutes,
            prepMethod: prepMethod,
            nutrition: nutrition
        )
    }

    /// The editable content, to prefill the editor.
    public var draft: RecipeDraft {
        RecipeDraft(
            title: title,
            summary: summary,
            meals: meals,
            servings: servings,
            prepMinutes: prepMinutes,
            prepMethod: prepMethod,
            ingredients: ingredientLines,
            instructions: instructions,
            nutrition: nutrition,
            source: source,
            notes: notes,
            isFavorite: isFavorite,
            imageData: imageData
        )
    }

    /// Copies every field except ingredients (handled by `RecipeStore`).
    func apply(_ draft: RecipeDraft) {
        title = draft.title
        summary = draft.summary
        mealTagsRaw = MealTags.encode(draft.meals)
        fieldsVersion = Recipe.currentFieldsVersion
        servings = draft.servings
        prepMinutes = draft.prepMinutes
        prepMethodRaw = draft.prepMethod?.rawValue
        instructions = draft.instructions
        energyKcal = draft.nutrition?.values.energyKcal
        protein = draft.nutrition?.values.protein
        carbohydrates = draft.nutrition?.values.carbohydrates
        fat = draft.nutrition?.values.fat
        nutritionBasisRaw = (draft.nutrition?.basis ?? .perServing).rawValue
        source = draft.source
        notes = draft.notes
        isFavorite = draft.isFavorite
        imageData = draft.imageData
    }
}

/// One ingredient line of a recipe. Phase 3 adds the link to a food and its nutrition.
@Model
public final class RecipeIngredient {
    public var id: UUID = UUID()
    /// Order within the recipe (0 = first).
    public var position: Int = 0
    public var quantity: Double?
    public var unit: String?
    public var name: String = ""
    /// JSON copy of the matched `Food` (values per 100 g/ml, source). Kept with
    /// the ingredient so the calculation works offline and does not change if a
    /// catalog or online database changes later. Nil = not matched yet.
    public var foodJSON: Data?
    public var recipe: Recipe?

    public init(line: IngredientLine, position: Int) {
        self.quantity = line.quantity
        self.unit = line.unit
        self.name = line.name
        self.position = position
    }

    public var line: IngredientLine {
        IngredientLine(quantity: quantity, unit: unit, name: name)
    }

    public var food: Food? {
        foodJSON.flatMap(Food.decoded(from:))
    }

    /// Nutrition of this ingredient with its matched food (or why it is pending).
    public var nutrition: IngredientNutrition {
        NutritionEngine.nutrition(of: line, food: food)
    }
}
#endif

#if canImport(SwiftData)
/// A recipe deleted on this iPhone after it was shared: the deletion is written
/// to the shared folder at the next sync, so the other iPhone deletes it too.
@Model
public final class DeletedRecipe {
    public var id: UUID = UUID()
    /// JSON of the `VersionVector` the recipe had when it was deleted.
    public var syncBaseJSON: Data?
    public var deletedAt: Date = Date()

    public init(id: UUID, syncBaseJSON: Data?, deletedAt: Date = Date()) {
        self.id = id
        self.syncBaseJSON = syncBaseJSON
        self.deletedAt = deletedAt
    }

    public var syncBase: VersionVector? {
        syncBaseJSON.flatMap { try? JSONDecoder().decode(VersionVector.self, from: $0) }
    }
}
#endif
