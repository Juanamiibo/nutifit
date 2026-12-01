import Testing
@testable import NutriFitCore

@Suite("Validation")
struct ValidationTests {
    // MARK: Profiles

    @Test func profileNameIsTrimmed() throws {
        #expect(try ProfileRules.validatedName("  Juan \n", existingNames: []) == "Juan")
    }

    @Test(arguments: ["", "   ", "\n\t"])
    func emptyProfileNameIsRejected(name: String) {
        #expect(throws: NutriFitError.invalidInput(field: "Name", reason: "This field is required.")) {
            try ProfileRules.validatedName(name, existingNames: [])
        }
    }

    @Test func overlongProfileNameIsRejected() {
        let name = String(repeating: "a", count: ProfileRules.maximumNameLength + 1)
        #expect(throws: NutriFitError.self) {
            try ProfileRules.validatedName(name, existingNames: [])
        }
        #expect(throws: Never.self) {
            try ProfileRules.validatedName(String(name.dropLast()), existingNames: [])
        }
    }

    @Test(arguments: ["juan", "JUAN", "Juán", " juan  "])
    func duplicateProfileNameIsRejectedIgnoringCaseAndAccents(name: String) {
        #expect(throws: NutriFitError.invalidInput(field: "Name", reason: "Another profile already uses this name.")) {
            try ProfileRules.validatedName(name, existingNames: ["Juan"])
        }
    }

    @Test func differentProfileNameIsAccepted() throws {
        #expect(try ProfileRules.validatedName("Dad", existingNames: ["Juan"]) == "Dad")
    }

    // MARK: Water

    @Test(arguments: [0.0, -250.0, .nan, .infinity, 5_000.1])
    func invalidWaterAmountsAreRejected(amount: Double) {
        #expect(throws: NutriFitError.self) {
            try WaterRules.validatedAmount(amount)
        }
    }

    @Test(arguments: [1.0, 250.0, 5_000.0])
    func validWaterAmountsAreAccepted(amount: Double) throws {
        #expect(try WaterRules.validatedAmount(amount) == amount)
    }

    // MARK: Nutrients and text

    @Test func invalidNutrientsAreRejected() {
        #expect(throws: NutriFitError.self) {
            try Validation.validatedNutrients(Nutrients(energyKcal: -10, protein: 0, carbohydrates: 0, fat: 0))
        }
    }

    @Test func diaryAndRecipeNamesAreRequired() {
        #expect(throws: NutriFitError.self) { try DiaryRules.validatedName("  ") }
        #expect(throws: NutriFitError.self) { try RecipeRules.validatedTitle("") }
        #expect(throws: Never.self) { try RecipeRules.validatedTitle("Lentil stew") }
    }

    @Test func comparisonKeyIgnoresCaseAccentsAndSpacing() {
        #expect(Validation.comparisonKey("  Crème   Brûlée ") == Validation.comparisonKey("creme brulee"))
        #expect(Validation.comparisonKey("Pollo") != Validation.comparisonKey("Polla"))
    }

    // MARK: Error messages

    @Test func foreignErrorsAreWrappedAsPersistenceErrors() {
        struct Boom: Error {}
        let wrapped = NutriFitError(Boom(), operation: "save the recipe")
        guard case .persistence(let operation, _) = wrapped else {
            Issue.record("Expected a persistence error, got \(wrapped)")
            return
        }
        #expect(operation == "save the recipe")
        #expect(wrapped.errorDescription == "Could not save the recipe.")
    }

    @Test func nutriFitErrorsAreNotRewrapped() {
        let original = NutriFitError.noActiveProfile
        #expect(NutriFitError(original, operation: "anything") == original)
    }
}
