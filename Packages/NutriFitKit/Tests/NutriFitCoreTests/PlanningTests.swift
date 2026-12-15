import Foundation
import Testing
@testable import NutriFitCore

@Suite("Plan week")
struct PlanWeekTests {
    @Test(arguments: [20261214, 20261215, 20261219, 20261220])
    func weeksRunFromMondayToSunday(day: Int) {
        let week = PlanWeek(containing: DayKey(rawValue: day)!)
        #expect(week.start.rawValue == 20261214)
        #expect(week.end.rawValue == 20261220)
        #expect(week.days.count == 7)
        #expect(week.contains(DayKey(rawValue: day)!))
    }

    @Test func movingAcrossTheYear() {
        let week = PlanWeek(containing: DayKey(rawValue: 20261231)!)
        #expect(week.start.rawValue == 20261228)
        #expect(week.end.rawValue == 20270103)
        #expect(week.next.start.rawValue == 20270104)
        #expect(week.next.previous == week)
        #expect(!week.contains(week.next.start))
    }

    @Test func servings() throws {
        #expect(try PlanRules.validatedServings(0) == 0)
        #expect(throws: NutriFitError.self) { try PlanRules.validatedServings(-1) }
        #expect(throws: NutriFitError.self) { try PlanRules.validatedServings(51) }
        #expect([0, 1, 4].map(PlanRules.servingsText) == ["Leftovers", "1 serving", "4 servings"])
    }
}

@Suite("Shopping list")
struct ShoppingListTests {
    private func recipe(_ title: String, planned: Int = 1, for servings: Int = 1, _ ingredients: String) -> PlannedRecipe {
        PlannedRecipe(title: title, plannedServings: planned, recipeServings: servings,
                      ingredients: IngredientLineParser.parseList(ingredients))
    }

    private func amounts(_ recipes: PlannedRecipe...) -> [String: String] {
        Dictionary(uniqueKeysWithValues: ShoppingList(recipes: recipes).items.map { ($0.name, $0.amountText) })
    }

    @Test func amountsAreScaledToThePlannedServings() {
        let list = amounts(recipe("Pasta", planned: 6, for: 4, "200 g pasta\n2 eggs\n1 tbsp oil"))
        #expect(list == ["Pasta": "300 g", "Eggs": "3", "Oil": "1.5 tbsp"])
    }

    @Test func theSameIngredientIsAddedAcrossRecipes() {
        let list = ShoppingList(recipes: [
            recipe("Wrap", "900 g chicken breast, cut into strips\n1 egg"),
            recipe("Pasta", "0.4 kg Chicken Breast (skinless)\n2 eggs, beaten"),
            recipe("Wrap", "100 g chicken breast")
        ])
        #expect(list.items.map(\.name) == ["Chicken breast", "Egg"])
        #expect(list.items.map(\.amountText) == ["1.4 kg", "3"])
        #expect(list.items[0].recipes == ["Wrap", "Pasta"], "Each recipe once")
    }

    @Test func unitsAreOnlyAddedWhenExact() {
        #expect(amounts(recipe("A", "200 g yogurt"), recipe("B", "1 cup yogurt\n1/2 cup yogurt")) == ["Yogurt": "200 g + 1.5 cup"])
        #expect(amounts(recipe("A", "250 ml milk\n1 l milk")) == ["Milk": "1.25 l"])
        #expect(amounts(recipe("A", "2 tsp paprika\n1 tbsp paprika")) == ["Paprika": "1 2/3 tbsp"])
        #expect(amounts(recipe("A", "1 tsp salt\n1 tsp salt")) == ["Salt": "2 tsp"])
    }

    @Test func spoonsAreRoundedToSomethingUsable() {
        #expect(amounts(recipe("A", planned: 5, for: 4, "1 tbsp oil\n1/4 tsp cumin")) == ["Oil": "1.25 tbsp", "Cumin": "0.3 tsp"])
        #expect(amounts(recipe("A", "8.5 tsp paprika")) == ["Paprika": "2.8 tbsp"])
    }

    @Test func spanishSpoonAbbreviations() {
        #expect(amounts(recipe("A", "1cda de mostaza\n2 cdtas de mostaza")) == ["Mostaza": "1 2/3 tbsp"])
        // Saved before "cda" was known: the unit is still in the name.
        let old = PlannedRecipe(title: "A", plannedServings: 2, recipeServings: 1, ingredients: [IngredientLine(quantity: 1, name: "cda de mostaza")])
        #expect(ShoppingList(recipes: [old]).items.map(\.amountText) == ["2 tbsp"])
    }

    @Test func ingredientsWithoutQuantityAreKept() {
        #expect(amounts(recipe("A", "Black pepper\nSpray oil")) == ["Black pepper": "", "Spray oil": ""])
        #expect(amounts(recipe("A", "1 tsp salt\nSalt")) == ["Salt": "1 tsp + extra"])
    }

    @Test func leftoversNeedNoShopping() {
        #expect(ShoppingList(recipes: [recipe("A", planned: 0, "200 g pasta")]).items.isEmpty)
    }

    @Test(arguments: [
        ("medium carrot, finely grated", "Medium carrot"),
        ("0% Greek yogurt (2/3 cup), for the ranch dip", "0% Greek yogurt"),
        ("cebolla, picada", "Cebolla"),
        ("diced chicken breast", "Chicken breast"),
        ("Salt to taste", "Salt"),
        ("Salt & pepper, to taste", "Salt & pepper"),
        ("salt, pepper and sumac", "Salt, pepper and sumac"),
        ("salt, 1 tsp pepper & 2 tsp sumac", "Salt, 1 tsp pepper & 2 tsp sumac"),
        ("Seasonings (optional): garlic powder, pink salt & pepper", "Seasonings: garlic powder, pink salt & pepper"),
        ("(optional)", "(optional)")
    ])
    func namesLoseThePreparationButNoIngredient(name: String, expected: String) {
        #expect(ShoppingList.shoppingName(name) == expected)
    }

    @Test func singularPluralAccentsAndCapitalsMatch() {
        #expect(ShoppingList.key(for: "Tomatoes") == ShoppingList.key(for: "tomato"))
        #expect(ShoppingList.key(for: "Plátanos") == ShoppingList.key(for: "platano"))
        #expect(ShoppingList.key(for: "Greek yoghurt") == ShoppingList.key(for: "Greek yogurt"))
        #expect(ShoppingList.key(for: "Salt & pepper") == ShoppingList.key(for: "salt and pepper"))
        #expect(ShoppingList.key(for: "0% Greek yogurt") != ShoppingList.key(for: "Greek yogurt"))
    }

    @Test func text() {
        let items = ShoppingList(recipes: [recipe("A", "200 g pasta\nSalt")]).items
        #expect(ShoppingList.text(title: "Shopping List", items: items) == "Shopping List\n- Pasta: 200 g\n- Salt")
    }
}
