import Foundation
import Testing
@testable import NutriFitCore

@Suite("Recipe nutrition and drafts")
struct RecipeNutritionTests {
    private let values = Nutrients(energyKcal: 1600, protein: 120, carbohydrates: 160, fat: 48)

    @Test func wholeRecipeValuesAreDividedPerServing() {
        let nutrition = RecipeNutrition(values: values, basis: .wholeRecipe)
        #expect(nutrition.total(servings: 4) == values)
        #expect(nutrition.perServing(servings: 4) == Nutrients(energyKcal: 400, protein: 30, carbohydrates: 40, fat: 12))
    }

    @Test func changingServingsKeepsWholeRecipeTotals() {
        let nutrition = RecipeNutrition(values: values, basis: .wholeRecipe)
        #expect(nutrition.total(servings: 2) == nutrition.total(servings: 8))
        #expect(nutrition.perServing(servings: 8).energyKcal == 200)
    }

    @Test func perServingValuesAreMultipliedForTotal() {
        let perServing = Nutrients(energyKcal: 430, protein: 32, carbohydrates: 40, fat: 12)
        let nutrition = RecipeNutrition(values: perServing, basis: .perServing)
        #expect(nutrition.perServing(servings: 3) == perServing)
        #expect(nutrition.total(servings: 3) == Nutrients(energyKcal: 1290, protein: 96, carbohydrates: 120, fat: 36))
    }

    @Test func noRoundingWhenDividing() {
        let nutrition = RecipeNutrition(values: Nutrients(energyKcal: 1000, protein: 10, carbohydrates: 10, fat: 10), basis: .wholeRecipe)
        let perServing = nutrition.perServing(servings: 3)
        #expect(abs(perServing.energyKcal - 333.3333333) < 1e-6)
        #expect(abs(perServing.energyKcal * 3 - 1000) < 1e-9)
    }

    @Test func emptyInputMeansUnknownNutrition() throws {
        #expect(try RecipeNutrition.fromInput(energyKcal: nil, protein: nil, carbohydrates: nil, fat: nil, basis: .perServing) == nil)
    }

    @Test func partialInputIsRejected() {
        #expect(throws: NutriFitError.self) {
            try RecipeNutrition.fromInput(energyKcal: 400, protein: nil, carbohydrates: 10, fat: 5, basis: .perServing)
        }
    }

    @Test func completeInputIsAccepted() throws {
        let nutrition = try RecipeNutrition.fromInput(energyKcal: 400, protein: 30, carbohydrates: 0, fat: 5, basis: .wholeRecipe)
        #expect(nutrition == RecipeNutrition(values: Nutrients(energyKcal: 400, protein: 30, carbohydrates: 0, fat: 5), basis: .wholeRecipe))
    }

    @Test func negativeInputIsRejected() {
        #expect(throws: NutriFitError.self) {
            try RecipeNutrition.fromInput(energyKcal: 400, protein: -1, carbohydrates: 0, fat: 5, basis: .wholeRecipe)
        }
    }

    @Test func draftValidationTrimsAndChecksRanges() throws {
        let draft = RecipeDraft(
            title: "  Lentil stew ",
            summary: " Hearty \n",
            servings: 4,
            prepMinutes: 45,
            ingredients: [IngredientLine(quantity: 200, unit: "g", name: " lentils "), IngredientLine(name: "  ")]
        )
        let valid = try draft.validated()
        #expect(valid.title == "Lentil stew")
        #expect(valid.summary == "Hearty")
        #expect(valid.ingredients == [IngredientLine(quantity: 200, unit: "g", name: "lentils")])

        #expect(throws: NutriFitError.self) { try RecipeDraft(title: "X", servings: 0).validated() }
        #expect(throws: NutriFitError.self) { try RecipeDraft(title: "X", servings: 101).validated() }
        #expect(throws: NutriFitError.self) { try RecipeDraft(title: "X", prepMinutes: -5).validated() }
        #expect(throws: NutriFitError.self) { try RecipeDraft(title: " ").validated() }
    }
}

@Suite("Recipe filters")
struct RecipeFilterTests {
    private func recipe(
        _ title: String,
        meals: Set<MealType> = [],
        favorite: Bool = false,
        prep: Int? = nil,
        perServing: Nutrients? = nil,
        ingredients: [String] = [],
        summary: String = "",
        method: PrepMethod? = nil
    ) -> RecipeFacts {
        RecipeFacts(
            id: UUID(),
            title: title,
            summary: summary,
            ingredientNames: ingredients,
            meals: meals,
            isFavorite: favorite,
            servings: 2,
            prepMinutes: prep,
            prepMethod: method,
            nutrition: perServing.map { RecipeNutrition(values: $0, basis: .perServing) }
        )
    }

    private var library: [RecipeFacts] {
        [
            recipe("Overnight oats", meals: [.breakfast, .snack], favorite: true, prep: 5,
                   perServing: Nutrients(energyKcal: 350, protein: 15, carbohydrates: 50, fat: 9), ingredients: ["oats", "milk"]),
            recipe("Chicken curry", meals: [.lunch, .dinner], prep: 40,
                   perServing: Nutrients(energyKcal: 600, protein: 45, carbohydrates: 50, fat: 22), ingredients: ["chicken", "rice"]),
            recipe("Lentil stew", meals: [.lunch], favorite: true, prep: 30,
                   perServing: Nutrients(energyKcal: 450, protein: 25, carbohydrates: 60, fat: 8), ingredients: ["lentils", "chorizo"], method: .thermomix),
            recipe("Mystery soup", summary: "Grandma's soup")
        ]
    }

    private func titles(_ filter: RecipeFilter) -> [String] {
        filter.apply(to: library).map(\.title)
    }

    @Test func noFilterReturnsAllSortedByTitle() {
        #expect(titles(RecipeFilter()) == ["Chicken curry", "Lentil stew", "Mystery soup", "Overnight oats"])
    }

    @Test func scopes() {
        var filter = RecipeFilter()
        filter.scope = .favorites
        #expect(titles(filter) == ["Lentil stew", "Overnight oats"])
        filter.scope = .meal(.lunch)
        #expect(titles(filter) == ["Chicken curry", "Lentil stew"], "Recipes can have several meal tags")
        filter.scope = .meal(.dinner)
        #expect(titles(filter) == ["Chicken curry"])
        filter.scope = .meal(.snack)
        #expect(titles(filter) == ["Overnight oats"])
    }

    @Test func searchCoversTitleSummaryAndIngredientsIgnoringAccents() {
        var filter = RecipeFilter()
        filter.searchText = "CHORIZO"
        #expect(titles(filter) == ["Lentil stew"])
        filter.searchText = "grandma"
        #expect(titles(filter) == ["Mystery soup"])
        filter.searchText = "currý chicken"
        #expect(titles(filter) == ["Chicken curry"])
        filter.searchText = "pizza"
        #expect(titles(filter).isEmpty)
    }

    @Test func nutritionFiltersUsePerServingAndExcludeUnknown() {
        var filter = RecipeFilter()
        filter.maxCaloriesPerServing = 450
        #expect(titles(filter) == ["Lentil stew", "Overnight oats"])
        filter.minProteinPerServing = 20
        #expect(titles(filter) == ["Lentil stew"])
        #expect(filter.activeFilterCount == 2)

        var fat = RecipeFilter()
        fat.maxFatPerServing = 10
        #expect(titles(fat) == ["Lentil stew", "Overnight oats"])

        var carbs = RecipeFilter()
        carbs.maxCarbohydratesPerServing = 50
        #expect(titles(carbs) == ["Chicken curry", "Overnight oats"])
    }

    @Test func preparationMethodFilter() {
        var filter = RecipeFilter()
        filter.prepMethod = .thermomix
        #expect(titles(filter) == ["Lentil stew"])
        #expect(filter.activeFilterCount == 1)
        filter.prepMethod = .airFryer
        #expect(titles(filter).isEmpty)
        filter.clearFilters()
        #expect(filter.prepMethod == nil)
    }

    @Test func prepTimeAndMealScopeFilters() {
        var filter = RecipeFilter()
        filter.maxPrepMinutes = 30
        #expect(titles(filter) == ["Lentil stew", "Overnight oats"])
        filter.scope = .meal(.lunch)
        #expect(titles(filter) == ["Lentil stew"])
    }

    @Test func mealTagsRoundTripAndLegacyMapping() {
        #expect(MealTags.encode([.dinner, .breakfast]) == "breakfast,dinner")
        #expect(MealTags.decode("breakfast,dinner,unknown") == [.breakfast, .dinner])
        #expect(MealTags.displayText([.dinner, .lunch]) == "Lunch, Dinner")
        #expect(RecipeCategory.legacyMealTags(categoryRaw: "breakfasts", mealTypeRaw: nil) == [.breakfast])
        #expect(RecipeCategory.legacyMealTags(categoryRaw: "meals", mealTypeRaw: "dinner") == [.lunch, .dinner])
        #expect(RecipeCategory.legacyMealTags(categoryRaw: "thermomix", mealTypeRaw: nil).isEmpty)
    }

    @Test func filtersCombineWithScopeAndSearch() {
        var filter = RecipeFilter()
        filter.scope = .favorites
        filter.searchText = "oats"
        filter.maxCaloriesPerServing = 400
        #expect(titles(filter) == ["Overnight oats"])
        filter.clearFilters()
        #expect(filter.activeFilterCount == 0)
        #expect(filter.searchText == "oats")
        #expect(filter.scope == .favorites)
    }

    @Test func perServingIsComputedFromWholeRecipe() {
        let facts = RecipeFacts(
            id: UUID(), title: "Big pot", servings: 4,
            nutrition: RecipeNutrition(values: Nutrients(energyKcal: 2000, protein: 100, carbohydrates: 200, fat: 80), basis: .wholeRecipe)
        )
        var filter = RecipeFilter()
        filter.maxCaloriesPerServing = 500
        #expect(filter.matches(facts))
        filter.maxCaloriesPerServing = 499
        #expect(!filter.matches(facts))
    }
}

@Suite("Duplicate detection")
struct DuplicateDetectorTests {
    private func facts(_ title: String, _ ingredients: [String] = []) -> RecipeFacts {
        RecipeFacts(id: UUID(), title: title, ingredientNames: ingredients)
    }

    @Test func sameTitleIgnoringCaseAccentsAndSpaces() {
        #expect(DuplicateDetector.isPossibleDuplicate(facts("Lentil Stew"), facts("  lentil   stew")))
        #expect(DuplicateDetector.isPossibleDuplicate(facts("Crème brûlée"), facts("creme brulee")))
    }

    @Test func similarTitleWithoutIngredients() {
        #expect(DuplicateDetector.isPossibleDuplicate(facts("Chicken curry"), facts("Chicken curry with rice")))
        #expect(!DuplicateDetector.isPossibleDuplicate(facts("Chicken curry"), facts("Beef curry")))
        #expect(!DuplicateDetector.isPossibleDuplicate(facts("Pancakes"), facts("Lentil stew")))
    }

    @Test func similarTitleNeedsSimilarIngredientsWhenBothHaveThem() {
        let a = facts("Chicken curry", ["chicken", "rice", "curry paste", "coconut milk"])
        let sameIngredients = facts("Chicken curry with rice", ["Chicken", "rice", "curry paste", "coconut milk"])
        let otherIngredients = facts("Chicken curry with rice", ["chicken", "potatoes", "yogurt", "garam masala"])
        #expect(DuplicateDetector.isPossibleDuplicate(a, sameIngredients))
        #expect(!DuplicateDetector.isPossibleDuplicate(a, otherIngredients))
    }

    @Test func aRecipeIsNotItsOwnDuplicate() {
        let recipe = facts("Lentil stew")
        #expect(DuplicateDetector.possibleDuplicates(of: recipe, in: [recipe]).isEmpty)
        let other = facts("Lentil stew")
        #expect(DuplicateDetector.possibleDuplicates(of: recipe, in: [recipe, other]).map(\.id) == [other.id])
    }
}

@Suite("Nutrition formatting")
struct NutritionFormatTests {
    private let english = Locale(identifier: "en_US")

    @Test func caloriesAreWholeNumbers() {
        #expect(NutritionFormat.kcal(430.4, locale: english) == "430 kcal")
        #expect(NutritionFormat.kcal(430.5, locale: english) == "431 kcal")
        #expect(NutritionFormat.kcal(2500, locale: english) == "2,500 kcal")
    }

    @Test func gramsHaveOneDecimal() {
        #expect(NutritionFormat.grams(12.34, locale: english) == "12.3 g")
        #expect(NutritionFormat.grams(12.35, locale: english) == "12.4 g")
        #expect(NutritionFormat.grams(8, locale: english) == "8.0 g")
    }

    @Test func summaryLine() {
        let line = NutritionFormat.summary(Nutrients(energyKcal: 430, protein: 32, carbohydrates: 40, fat: 12.25), locale: english)
        #expect(line == "430 kcal · P 32.0 g · C 40.0 g · F 12.3 g")
    }
}
