import SwiftUI
import SwiftData
import NutriFitCore
import NutriFitData

/// Everything about one recipe, with favorite, edit and delete.
struct RecipeDetailView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(ProfileSession.self) private var session
    @Query private var matches: [Recipe]
    @State private var isAddingToDiary = false
    @State private var isEditing = false
    @State private var isConfirmingDeletion = false
    @State private var isConfirmingCalculation = false
    @State private var linkingIngredient: RecipeIngredient?
    @State private var error: NutriFitError?

    init(recipeID: UUID) {
        _matches = Query(filter: #Predicate<Recipe> { $0.id == recipeID })
    }

    var body: some View {
        if let recipe = matches.first {
            content(recipe)
                .navigationTitle(recipe.title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { toolbar(recipe) }
                .sheet(isPresented: $isEditing) {
                    RecipeEditorView(mode: .edit(recipe))
                }
                .sheet(item: $linkingIngredient) { ingredient in
                    IngredientLinkView(ingredient: ingredient)
                }
                .sheet(isPresented: $isAddingToDiary) {
                    addToDiarySheet(recipe)
                }
                .confirmationDialog("Delete Recipe?", isPresented: $isConfirmingDeletion, titleVisibility: .visible) {
                    Button("Delete", role: .destructive) { delete(recipe) }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text("“\(recipe.title)” will be deleted from the recipe library.")
                }
                .errorAlert($error)
        } else {
            ContentUnavailableView("Recipe Not Found", systemImage: "book", description: Text("It may have been deleted."))
        }
    }

    private func content(_ recipe: Recipe) -> some View {
        List {
            if let theirs = recipe.syncConflict {
                ConflictSection(recipe: recipe, theirs: theirs)
            }
            if let data = recipe.imageData, let image = UIImage(data: data) {
                Section {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(height: 220)
                        .clipped()
                        .listRowInsets(EdgeInsets())
                        .accessibilityHidden(true)
                }
            }

            Section {
                Text(recipe.title)
                    .font(.title2.weight(.bold))
                if !recipe.summary.isEmpty {
                    Text(recipe.summary)
                        .foregroundStyle(.secondary)
                }
                LabeledContent("Meals", value: recipe.meals.isEmpty ? "Not set" : MealTags.displayText(recipe.meals))
                LabeledContent("Servings", value: "\(recipe.servings)")
                if let method = recipe.prepMethod {
                    LabeledContent("Method", value: method.displayName)
                }
                if let minutes = recipe.prepMinutes {
                    LabeledContent("Preparation Time", value: "\(minutes) min")
                }
            }

            Section {
                if recipe.facts.nutritionPerServing != nil {
                    Button {
                        isAddingToDiary = true
                    } label: {
                        Label("Add to Diary", systemImage: "plus.circle.fill")
                    }
                    .accessibilityIdentifier("addRecipeToDiaryButton")
                } else {
                    Text("Add nutrition values to log this recipe in the diary.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }

            nutritionSection(recipe)
            calculationSection(recipe)

            Section {
                let ingredients = recipe.sortedIngredients
                if ingredients.isEmpty {
                    Text("No ingredients").foregroundStyle(.secondary)
                } else {
                    ForEach(ingredients) { ingredient in
                        Button {
                            linkingIngredient = ingredient
                        } label: {
                            IngredientRow(ingredient: ingredient)
                        }
                    }
                }
            } header: {
                Text("Ingredients")
            } footer: {
                if !recipe.sortedIngredients.isEmpty {
                    Text("Tap an ingredient to match it to a food.")
                }
            }

            if !recipe.instructions.isEmpty {
                Section("Instructions") {
                    Text(recipe.instructions)
                }
            }

            if !recipe.notes.isEmpty {
                Section("Notes") {
                    Text(recipe.notes)
                }
            }

            if !recipe.source.isEmpty {
                Section("Source") {
                    if let url = URL(string: recipe.source), let scheme = url.scheme, ["http", "https"].contains(scheme.lowercased()) {
                        Link(recipe.source, destination: url)
                    } else {
                        Text(recipe.source)
                    }
                }
            }
        }
    }

    /// The meal for "Add to Diary": the one for this time of day if the recipe
    /// suits it, otherwise the recipe's first meal tag.
    private func defaultMeal(for recipe: Recipe) -> MealType {
        let now = MealType.suggested(at: AppClock.now())
        if recipe.meals.isEmpty || recipe.meals.contains(now) { return now }
        return MealTags.sorted(recipe.meals).first ?? now
    }

    /// Logs servings of this recipe for the active profile, today by default.
    @ViewBuilder
    private func addToDiarySheet(_ recipe: Recipe) -> some View {
        if let profileID = session.activeProfileID, let perServing = recipe.facts.nutritionPerServing {
            NavigationStack {
                AmountView(
                    target: LogTarget(
                        name: recipe.title,
                        source: .recipe(id: recipe.id, title: recipe.title, perServing: perServing, status: recipe.appliedCalculationStatus)
                    ),
                    profileID: profileID,
                    day: DayKey.today(),
                    mealType: defaultMeal(for: recipe)
                ) {
                    isAddingToDiary = false
                }
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { isAddingToDiary = false }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func nutritionSection(_ recipe: Recipe) -> some View {
        if let nutrition = recipe.nutrition {
            let perServing = nutrition.perServing(servings: recipe.servings)
            let total = nutrition.total(servings: recipe.servings)
            Section {
                Grid(alignment: .trailing, horizontalSpacing: 16, verticalSpacing: 8) {
                    GridRow {
                        Text("").gridColumnAlignment(.leading)
                        Text("Per Serving").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        Text("Whole Recipe").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    }
                    nutrientRow("Calories", NutritionFormat.kcal(perServing.energyKcal), NutritionFormat.kcal(total.energyKcal))
                    nutrientRow("Protein", NutritionFormat.grams(perServing.protein), NutritionFormat.grams(total.protein))
                    nutrientRow("Carbohydrates", NutritionFormat.grams(perServing.carbohydrates), NutritionFormat.grams(total.carbohydrates))
                    nutrientRow("Fat", NutritionFormat.grams(perServing.fat), NutritionFormat.grams(total.fat))
                }
            } header: {
                Text("Nutrition")
            } footer: {
                Text(nutritionFooter(recipe, nutrition))
            }
        } else {
            Section("Nutrition") {
                Text("Not entered").foregroundStyle(.secondary)
            }
        }
    }

    private func nutritionFooter(_ recipe: Recipe, _ nutrition: RecipeNutrition) -> String {
        if let status = recipe.appliedCalculationStatus {
            return "Calculated from ingredients · \(status.displayName). \(status.explanation)"
        }
        return nutrition.basis == .perServing ? "Entered per serving." : "Entered for the whole recipe."
    }

    /// The calculation from the matched ingredients, offered — never applied automatically.
    @ViewBuilder
    private func calculationSection(_ recipe: Recipe) -> some View {
        if let calculation = recipe.calculation {
            let alreadyApplied = recipe.nutritionSource == .calculated
                && recipe.nutrition?.values == calculation.total
                && recipe.appliedCalculationStatus == calculation.status
            Section {
                LabeledContent("Status") {
                    Label(calculation.status.displayName, systemImage: statusIcon(calculation.status))
                        .foregroundStyle(statusColor(calculation.status))
                }
                .accessibilityIdentifier("calculationStatus")
                LabeledContent("Per Serving", value: NutritionFormat.summary(calculation.perServing(servings: recipe.servings)))
                LabeledContent("Whole Recipe", value: NutritionFormat.summary(calculation.total))
                if calculation.pendingCount > 0 {
                    Text("\(calculation.pendingCount) of \(calculation.results.count) ingredients pending.")
                        .foregroundStyle(.orange)
                }
                if !alreadyApplied && calculation.pendingCount < calculation.results.count {
                    Button("Use Calculated Values") {
                        if recipe.nutrition != nil && recipe.nutritionSource == .manual {
                            isConfirmingCalculation = true
                        } else {
                            applyCalculation(recipe)
                        }
                    }
                    .accessibilityIdentifier("useCalculatedButton")
                }
            } header: {
                Text("Calculated from Ingredients")
            } footer: {
                Text(calculation.status.explanation)
            }
            .confirmationDialog("Replace Nutrition?", isPresented: $isConfirmingCalculation, titleVisibility: .visible) {
                Button("Use Calculated Values") { applyCalculation(recipe) }
                Button("Keep Current Values", role: .cancel) {}
            } message: {
                Text("The values you entered will be replaced by the calculation from the ingredients.")
            }
        }
    }

    private func statusIcon(_ status: CalculationStatus) -> String {
        switch status {
        case .complete: "checkmark.circle.fill"
        case .estimated: "circle.lefthalf.filled"
        case .partial: "exclamationmark.triangle.fill"
        }
    }

    private func statusColor(_ status: CalculationStatus) -> Color {
        switch status {
        case .complete: .green
        case .estimated: .blue
        case .partial: .orange
        }
    }

    private func applyCalculation(_ recipe: Recipe) {
        do {
            try RecipeStore(context: context).applyCalculation(to: recipe)
        } catch {
            self.error = NutriFitError(error, operation: "use the calculated values")
        }
    }

    private func nutrientRow(_ name: String, _ perServing: String, _ total: String) -> some View {
        GridRow {
            Text(name).gridColumnAlignment(.leading)
            Text(perServing).monospacedDigit()
            Text(total).monospacedDigit().foregroundStyle(.secondary)
        }
    }

    @ToolbarContentBuilder
    private func toolbar(_ recipe: Recipe) -> some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            Button {
                toggleFavorite(recipe)
            } label: {
                Label(
                    recipe.isFavorite ? "Remove from Favorites" : "Add to Favorites",
                    systemImage: recipe.isFavorite ? "star.fill" : "star"
                )
            }
            .tint(.yellow)
            .accessibilityIdentifier("favoriteButton")

            Menu {
                Button("Edit", systemImage: "pencil") { isEditing = true }
                Button("Delete", systemImage: "trash", role: .destructive) { isConfirmingDeletion = true }
            } label: {
                Label("More", systemImage: "ellipsis.circle")
            }
            .accessibilityIdentifier("recipeMenu")
        }
    }

    private func toggleFavorite(_ recipe: Recipe) {
        do {
            try RecipeStore(context: context).setFavorite(recipe, !recipe.isFavorite)
        } catch {
            self.error = NutriFitError(error, operation: "update the favorite")
        }
    }

    private func delete(_ recipe: Recipe) {
        do {
            try RecipeStore(context: context).delete(recipe)
            dismiss()
        } catch {
            self.error = NutriFitError(error, operation: "delete the recipe")
        }
    }
}

/// An ingredient with its matched food and contribution, or why it is pending.
/// Shown when the recipe was changed on both iPhones before they synced:
/// the user chooses which version stays (the other one is discarded).
private struct ConflictSection: View {
    let recipe: Recipe
    let theirs: SharedRecipe

    @Environment(\.modelContext) private var context
    @Environment(SharedLibraryController.self) private var library
    @State private var error: NutriFitError?

    var body: some View {
        Section {
            Text("This recipe was also changed on the other iPhone (\(theirs.modifiedAt.formatted(date: .abbreviated, time: .shortened))). Choose which version to keep on both iPhones.")
                .font(.subheadline)
            LabeledContent("Other iPhone", value: summary(title: theirs.title, servings: theirs.servings, kcal: theirs.nutrition?.values.energyKcal))
            Button("Keep This iPhone's Version") { resolve(keepThisIPhone: true) }
                .accessibilityIdentifier("keepMineButton")
            Button("Use the Other iPhone's Version") { resolve(keepThisIPhone: false) }
                .accessibilityIdentifier("useTheirsButton")
        } header: {
            Label("Changed on Both iPhones", systemImage: "exclamationmark.arrow.triangle.2.circlepath")
                .foregroundStyle(.orange)
        }
        .errorAlert($error)
    }

    private func summary(title: String, servings: Int, kcal: Double?) -> String {
        var parts = [title, "\(servings) servings"]
        if let kcal { parts.append(NutritionFormat.kcal(kcal)) }
        return parts.joined(separator: " · ")
    }

    private func resolve(keepThisIPhone: Bool) {
        do {
            try library.resolveConflict(recipe, keepThisIPhone: keepThisIPhone, context: context)
        } catch {
            self.error = NutriFitError(error, operation: "resolve the conflict")
        }
    }
}

private struct IngredientRow: View {
    let ingredient: RecipeIngredient

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(ingredient.line.text)
                .foregroundStyle(.primary)
            if let food = ingredient.food {
                Text(food.name)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                ResultPreview(nutrition: ingredient.nutrition)
            } else {
                Label("Tap to match a food", systemImage: "link")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}
