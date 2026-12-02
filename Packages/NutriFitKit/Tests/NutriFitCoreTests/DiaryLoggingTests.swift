import Foundation
import Testing
@testable import NutriFitCore

@Suite("Diary logging")
struct DiaryLoggingTests {
    private let chicken = FoodCatalog.food(id: "usda:171077")!  // 120 kcal / 100 g
    private let milk = FoodCatalog.food(id: "usda:171265")!     // 61 kcal / 100 g, has density
    private let egg = FoodCatalog.food(id: "usda:171287")!      // 1 large = 50 g
    private let bread = FoodCatalog.food(id: "usda:174924")!    // 1 slice = 29 g
    private let stew = Nutrients(energyKcal: 450, protein: 25, carbohydrates: 60, fat: 10)

    @Test func gramsOfAFood() throws {
        let result = try DiaryLogging.calculate(.food(chicken), quantity: 150, unit: "g")
        #expect(result.nutrients.energyKcal == 180)
        #expect(result.nutrients.protein == 33.75)
        #expect(result.status == .complete)
    }

    @Test func changingTheAmountRecalculates() throws {
        let small = try DiaryLogging.calculate(.food(chicken), quantity: 100, unit: "g")
        let big = try DiaryLogging.calculate(.food(chicken), quantity: 250, unit: "g")
        #expect(small.nutrients.energyKcal == 120)
        #expect(big.nutrients.energyKcal == 300)
    }

    @Test func millilitresUseDensityAndAreEstimated() throws {
        let result = try DiaryLogging.calculate(.food(milk), quantity: 250, unit: "ml")
        #expect(abs(result.nutrients.energyKcal - 157.3) < 0.1)
        #expect(result.status == .estimated)
    }

    @Test func piecesAndSlices() throws {
        #expect(try DiaryLogging.calculate(.food(egg), quantity: 2, unit: "piece").nutrients.energyKcal == 143)
        let toast = try DiaryLogging.calculate(.food(bread), quantity: 2, unit: "slice")
        #expect(abs(toast.nutrients.energyKcal - 58 * 2.66) < 1e-9)
    }

    @Test func recipeServingsIncludingFractionsAndMultiples() throws {
        let source = DiaryItemSource.recipe(id: UUID(), title: "Lentil stew", perServing: stew, status: nil)
        #expect(try DiaryLogging.calculate(source, quantity: 0.5, unit: "serving").nutrients == stew.scaled(by: 0.5))
        #expect(try DiaryLogging.calculate(source, quantity: 1, unit: "serving").nutrients == stew)
        #expect(try DiaryLogging.calculate(source, quantity: 2, unit: "serving").nutrients.energyKcal == 900)
        #expect(throws: NutriFitError.self) { try DiaryLogging.calculate(source, quantity: 200, unit: "g") }
    }

    @Test func partialRecipeStaysPartial() throws {
        let source = DiaryItemSource.recipe(id: UUID(), title: "Stew", perServing: stew, status: .partial)
        #expect(try DiaryLogging.calculate(source, quantity: 1, unit: "serving").status == .partial)
    }

    @Test func customMeal() throws {
        let result = try DiaryLogging.calculate(.custom(perServing: stew), quantity: 1.5, unit: "serving")
        #expect(result.nutrients.energyKcal == 675)
        #expect(result.status == .complete)
    }

    @Test func invalidAmountsAreRejected() {
        for quantity in [0.0, -1, .nan, .infinity, 10_001] {
            #expect(throws: NutriFitError.self) { try DiaryLogging.calculate(.food(chicken), quantity: quantity, unit: "g") }
        }
        // A unit that cannot be calculated for this food is an error, not a guess.
        #expect(throws: NutriFitError.self) { try DiaryLogging.calculate(.food(chicken), quantity: 1, unit: "piece") }
    }

    @Test func unitsOfferedMatchWhatCanBeCalculated() {
        #expect(DiaryLogging.units(for: .food(chicken)) == ["g"])
        #expect(DiaryLogging.units(for: .food(milk)) == ["g", "ml"])
        #expect(DiaryLogging.units(for: .food(egg)) == ["g", "piece"])
        #expect(DiaryLogging.units(for: .custom(perServing: stew)) == ["serving"])
        for food in FoodCatalog.foods {
            for unit in DiaryLogging.units(for: .food(food)) {
                #expect(throws: Never.self) { try DiaryLogging.calculate(.food(food), quantity: 1, unit: unit) }
            }
        }
    }

    @Test func sourceRoundTripsThroughJSON() throws {
        let sources: [DiaryItemSource] = [
            .food(chicken),
            .recipe(id: UUID(), title: "Stew", perServing: stew, status: .estimated),
            .custom(perServing: stew)
        ]
        for source in sources {
            let data = try JSONEncoder().encode(source)
            #expect(try JSONDecoder().decode(DiaryItemSource.self, from: data) == source)
        }
    }

    @Test func amountText() {
        #expect(DiaryLogging.amountText(quantity: 150, unit: "g") == "150 g")
        #expect(DiaryLogging.amountText(quantity: 1, unit: "serving") == "1 serving")
        #expect(DiaryLogging.amountText(quantity: 1.5, unit: "serving") == "1.5 servings")
        #expect(DiaryLogging.amountText(quantity: 2, unit: "piece") == "2 pieces")
    }
}

@Suite("Day summary")
struct DaySummaryTests {
    @Test func totalsPerMealAndDay() {
        let lines = [
            DiaryLine(mealType: .breakfast, nutrients: Nutrients(energyKcal: 350, protein: 15, carbohydrates: 50, fat: 9)),
            DiaryLine(mealType: .lunch, nutrients: Nutrients(energyKcal: 600, protein: 40, carbohydrates: 60, fat: 20)),
            DiaryLine(mealType: .lunch, nutrients: Nutrients(energyKcal: 100, protein: 1, carbohydrates: 20, fat: 0.5), status: .estimated)
        ]
        let summary = DaySummary(lines: lines)
        #expect(summary.total == Nutrients(energyKcal: 1050, protein: 56, carbohydrates: 130, fat: 29.5))
        #expect(summary.total(for: .lunch).energyKcal == 700)
        #expect(summary.total(for: .dinner) == .zero)
        #expect(summary.entryCount == 3)
        #expect(summary.hasEstimatedData)
        #expect(!summary.hasPartialData)
    }

    @Test func emptyDay() {
        let summary = DaySummary(lines: [])
        #expect(summary.total == .zero)
        #expect(summary.entryCount == 0)
    }

    @Test func partialEntriesAreFlagged() {
        let summary = DaySummary(lines: [DiaryLine(mealType: .dinner, nutrients: .zero, status: .partial)])
        #expect(summary.hasPartialData)
    }
}

@Suite("Suggested meal")
struct SuggestedMealTests {
    @Test(arguments: [(7, MealType.breakfast), (10, .breakfast), (11, .lunch), (15, .lunch), (16, .snack), (18, .snack), (19, .dinner), (23, .dinner), (0, .breakfast)])
    func mealForHour(hour: Int, expected: MealType) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Madrid")!
        let date = calendar.date(from: DateComponents(year: 2026, month: 12, day: 2, hour: hour, minute: 30))!
        #expect(MealType.suggested(at: date, calendar: calendar) == expected)
    }
}
