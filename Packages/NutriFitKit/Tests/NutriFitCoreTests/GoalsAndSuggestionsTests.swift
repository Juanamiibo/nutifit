import Foundation
import Testing
@testable import NutriFitCore

@Suite("Goals and preferences")
struct GoalsTests {
    @Test func targetsAreOptionalAndValidated() throws {
        #expect(NutritionTargets.none.isEmpty)
        let targets = NutritionTargets(energyKcal: 2600, protein: 150, carbohydrates: 300, fat: 80)
        #expect(try targets.validated() == targets)
        #expect(throws: NutriFitError.self) { try NutritionTargets(energyKcal: 0).validated() }
        #expect(throws: NutriFitError.self) { try NutritionTargets(energyKcal: 25_000).validated() }
        #expect(throws: NutriFitError.self) { try NutritionTargets(protein: -5).validated() }
        #expect(throws: Never.self) { try NutritionTargets(protein: 120).validated() }
    }

    @Test func remainingNeverGoesBelowZero() {
        let targets = NutritionTargets(energyKcal: 2000, protein: 100)
        let left = targets.remaining(after: Nutrients(energyKcal: 1500, protein: 120, carbohydrates: 10, fat: 5))
        #expect(left == Nutrients(energyKcal: 500, protein: 0, carbohydrates: 0, fat: 0))
        #expect(NutritionTargets(protein: 100).remaining(after: .zero) == nil, "Needs a calorie target")
    }

    @Test func preferenceLists() {
        #expect(FoodPreferences.items(" mushrooms, olives ,\n coriander,, ") == ["mushrooms", "olives", "coriander"])
    }

    @Test func dislikedFoodsAreFoundIgnoringCaseAccentsAndPlural() {
        let texts = ["Champiñón laminado", "2 Olives", "rice"]
        #expect(FoodPreferences.matches(disliked: ["champiñon", "olive", "fish"], in: texts) == ["champiñon", "olive"])
        #expect(FoodPreferences.matches(disliked: ["mushrooms"], in: ["Mushrooms, white, raw"]) == ["mushrooms"])
        #expect(FoodPreferences.matches(disliked: ["tomatoes"], in: ["1 tomato"]) == ["tomatoes"])
        #expect(FoodPreferences.matches(disliked: ["pea"], in: ["chickpeas"]).isEmpty == false, "Substring match is accepted")
        #expect(FoodPreferences.matches(disliked: ["  "], in: ["anything"]).isEmpty)
    }

    @Test func goalNames() {
        #expect(GoalType.allCases.map(\.displayName) == ["Muscle Gain", "Maintenance", "Weight Loss"])
    }
}

@Suite("Meal suggestions")
struct MealSuggestionTests {
    private let targets = NutritionTargets(energyKcal: 2000, protein: 120, carbohydrates: 220, fat: 70)

    private func candidate(_ title: String, _ kcal: Double, _ p: Double, _ c: Double, _ f: Double, meal: MealType? = nil, disliked: [String] = []) -> SuggestionCandidate {
        SuggestionCandidate(id: UUID(), title: title, perServing: Nutrients(energyKcal: kcal, protein: p, carbohydrates: c, fat: f), meals: meal.map { [$0] } ?? [], dislikedMatches: disliked)
    }

    @Test func remainingMealsAreThoseWithoutEntries() {
        #expect(MealSuggester.remainingMeals(logged: [.breakfast, .lunch]) == [.snack, .dinner])
        #expect(MealSuggester.remainingMeals(logged: []) == MealType.allCases)
    }

    @Test func budgetSplitsWhatIsLeftByMealShare() throws {
        // 2000 − 1200 consumed = 800 kcal left for snack (0.10) and dinner (0.30).
        let consumed = Nutrients(energyKcal: 1200, protein: 80, carbohydrates: 140, fat: 40)
        let dinner = try #require(MealSuggester.budget(for: .dinner, remainingMeals: [.snack, .dinner], targets: targets, consumed: consumed))
        let snack = try #require(MealSuggester.budget(for: .snack, remainingMeals: [.snack, .dinner], targets: targets, consumed: consumed))
        #expect(abs(dinner.energyKcal - 600) < 1e-9)
        #expect(abs(snack.energyKcal - 200) < 1e-9)
        #expect(abs(dinner.protein - 30) < 1e-9)
        #expect(MealSuggester.budget(for: .lunch, remainingMeals: [.snack, .dinner], targets: targets, consumed: consumed) == nil)
        #expect(MealSuggester.budget(for: .dinner, remainingMeals: [.dinner], targets: .none, consumed: consumed) == nil)
    }

    @Test func bestFittingRecipesComeFirst() {
        let budget = Nutrients(energyKcal: 600, protein: 40, carbohydrates: 60, fat: 20)
        let list = MealSuggester.suggestions(for: .dinner, budget: budget, targets: targets, candidates: [
            candidate("Pizza", 1100, 40, 120, 50),
            candidate("Chicken and rice", 590, 42, 62, 18, meal: .dinner),
            candidate("Salad", 150, 5, 10, 10)
        ])
        #expect(list.first?.title == "Chicken and rice")
        #expect(list.first?.servings == 1)
        #expect(list.first?.fitLabel == "Good fit")
        #expect(!list.contains { $0.title == "Salad" && $0.servings == 1 }, "Too small at 1 serving")
    }

    @Test func servingsAdjustToTheBudget() throws {
        let budget = Nutrients(energyKcal: 600, protein: 40, carbohydrates: 60, fat: 20)
        let list = MealSuggester.suggestions(for: .lunch, budget: budget, targets: targets, candidates: [candidate("Lentil stew", 300, 20, 30, 10)])
        let stew = try #require(list.first)
        #expect(stew.servings == 2)
        #expect(stew.nutrients.energyKcal == 600)
    }

    @Test func dislikedRecipesAreNeverSuggested() {
        let budget = Nutrients(energyKcal: 600, protein: 40, carbohydrates: 60, fat: 20)
        let list = MealSuggester.suggestions(for: .dinner, budget: budget, targets: targets, candidates: [
            candidate("Mushroom risotto", 600, 40, 60, 20, disliked: ["mushrooms"])
        ])
        #expect(list.isEmpty)
    }

    @Test func noSuggestionsWhenNothingIsLeft() {
        let list = MealSuggester.suggestions(for: .dinner, budget: Nutrients(energyKcal: 20, protein: 0, carbohydrates: 0, fat: 0), targets: targets, candidates: [candidate("Anything", 300, 20, 30, 10)])
        #expect(list.isEmpty)
    }

    @Test func atMostThreeSuggestions() {
        let budget = Nutrients(energyKcal: 500, protein: 30, carbohydrates: 50, fat: 15)
        let candidates = (0..<6).map { candidate("Recipe \($0)", 480 + Double($0) * 10, 30, 50, 15) }
        #expect(MealSuggester.suggestions(for: .lunch, budget: budget, targets: targets, candidates: candidates).count == 3)
    }
}

@Suite("Meal schedule")
struct MealScheduleTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Madrid")!
        return calendar
    }

    private func at(_ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: 7, hour: hour, minute: minute))!
    }

    @Test func proposesTheNextMealNotLoggedYet() {
        let schedule = MealSchedule.standard
        #expect(schedule.upcomingMeal(at: at(7), logged: [], calendar: calendar) == .breakfast)
        #expect(schedule.upcomingMeal(at: at(9, 45), logged: [], calendar: calendar) == .breakfast, "Within 90 minutes of 8:30")
        #expect(schedule.upcomingMeal(at: at(10, 30), logged: [], calendar: calendar) == .lunch, "Breakfast time is long past")
        #expect(schedule.upcomingMeal(at: at(13), logged: [.breakfast], calendar: calendar) == .lunch)
        #expect(schedule.upcomingMeal(at: at(15), logged: [.breakfast, .lunch], calendar: calendar) == .snack)
        #expect(schedule.upcomingMeal(at: at(20), logged: [.breakfast, .lunch, .snack], calendar: calendar) == .dinner)
    }

    @Test func lateAtNightTheLastMissingMealIsProposed() {
        #expect(MealSchedule.standard.upcomingMeal(at: at(23, 30), logged: [.breakfast, .lunch], calendar: calendar) == .dinner)
    }

    @Test func nothingWhenEveryMealIsLogged() {
        #expect(MealSchedule.standard.upcomingMeal(at: at(12), logged: Set(MealType.allCases), calendar: calendar) == nil)
    }

    @Test func customTimesAreRespected() {
        var schedule = MealSchedule.standard
        schedule.set(MealTime(hour: 13, minute: 0), for: .lunch)
        #expect(schedule.time(for: .lunch).text == "13:00")
        #expect(schedule.upcomingMeal(at: at(14, 45), logged: [.breakfast], calendar: calendar) == .snack, "13:00 + 90 min has passed")
        #expect(MealTime(hour: 8, minute: 5).text == "08:05")
    }
}
