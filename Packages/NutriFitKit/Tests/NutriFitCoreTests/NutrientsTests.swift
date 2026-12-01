import Testing
@testable import NutriFitCore

@Suite("Nutrients")
struct NutrientsTests {
    private let sample = Nutrients(energyKcal: 200, protein: 20, carbohydrates: 10, fat: 5)

    @Test func additionSumsEveryField() {
        let other = Nutrients(energyKcal: 50, protein: 1.5, carbohydrates: 12, fat: 0.25)
        #expect(sample + other == Nutrients(energyKcal: 250, protein: 21.5, carbohydrates: 22, fat: 5.25))
    }

    @Test func compoundAssignmentAdds() {
        var total = Nutrients.zero
        total += sample
        total += sample
        #expect(total == sample.scaled(by: 2))
    }

    @Test func scalingByHalfServing() {
        #expect(sample.scaled(by: 0.5) == Nutrients(energyKcal: 100, protein: 10, carbohydrates: 5, fat: 2.5))
    }

    @Test func scalingByZeroIsZero() {
        #expect(sample.scaled(by: 0) == .zero)
    }

    @Test func totalOfEmptySequenceIsZero() {
        #expect([Nutrients]().total() == .zero)
    }

    @Test func totalKeepsFullPrecision() {
        // Ten entries of 0.1 g must add up to 1.0 g (within floating point tolerance),
        // proving no per-entry rounding happens.
        let tenth = Nutrients(energyKcal: 0.1, protein: 0.1, carbohydrates: 0.1, fat: 0.1)
        let total = Array(repeating: tenth, count: 10).total()
        #expect(abs(total.protein - 1.0) < 1e-12)
        #expect(abs(total.energyKcal - 1.0) < 1e-12)
    }

    @Test func validityRejectsNegativeAndNonFiniteValues() {
        #expect(sample.isValid)
        #expect(Nutrients.zero.isValid)
        #expect(!Nutrients(energyKcal: -1, protein: 0, carbohydrates: 0, fat: 0).isValid)
        #expect(!Nutrients(energyKcal: 0, protein: .nan, carbohydrates: 0, fat: 0).isValid)
        #expect(!Nutrients(energyKcal: 0, protein: 0, carbohydrates: .infinity, fat: 0).isValid)
        #expect(!Nutrients(energyKcal: 0, protein: 0, carbohydrates: 0, fat: -0.1).isValid)
    }

    @Test func mealTypesAreInDayOrder() {
        #expect(MealType.allCases == [.breakfast, .lunch, .snack, .dinner])
        #expect(MealType.allCases.map(\.dayOrder) == [0, 1, 2, 3])
        #expect(MealType.allCases.map(\.displayName) == ["Breakfast", "Lunch", "Snack", "Dinner"])
    }
}
