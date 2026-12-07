import SwiftUI
import NutriFitCore

/// Shown before saving a recipe that looks like one already in the library.
/// Nothing is merged or deleted: the user saves anyway or goes back to editing.
struct DuplicateReviewView: View {
    let newRecipe: RecipeFacts
    let existing: [RecipeFacts]
    let onSaveAnyway: () -> Void
    let onCancel: () -> Void

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("This recipe looks similar to \(existing.count == 1 ? "one" : "some") already in the library. Compare them and decide whether to save yours anyway.")
                }
                ForEach(existing) { recipe in
                    Section("Existing Recipe") {
                        RecipeComparisonRows(recipe: recipe)
                    }
                }
                Section("Your Recipe") {
                    RecipeComparisonRows(recipe: newRecipe)
                }
            }
            .navigationTitle("Possible Duplicate")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Keep Editing", action: onCancel)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save Anyway", action: onSaveAnyway)
                        .accessibilityIdentifier("saveAnywayButton")
                }
            }
        }
        .interactiveDismissDisabled()
    }
}

private struct RecipeComparisonRows: View {
    let recipe: RecipeFacts

    var body: some View {
        Text(recipe.title).font(.headline)
        LabeledContent("Meals", value: recipe.meals.isEmpty ? "–" : MealTags.displayText(recipe.meals))
        LabeledContent("Servings", value: "\(recipe.servings)")
        LabeledContent("Calories per Serving", value: recipe.nutritionPerServing.map { NutritionFormat.kcal($0.energyKcal) } ?? "–")
        if !recipe.ingredientNames.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text("Ingredients").foregroundStyle(.secondary)
                Text(recipe.ingredientNames.joined(separator: ", "))
            }
        }
    }
}
