import SwiftUI
import SwiftData
import NutriFitCore
import NutriFitData

/// Everything about one recipe, with favorite, edit and delete.
struct RecipeDetailView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var matches: [Recipe]
    @State private var isEditing = false
    @State private var isConfirmingDeletion = false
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
                LabeledContent("Category", value: recipe.category.displayName)
                if let mealType = recipe.mealType {
                    LabeledContent("Meal Type", value: mealType.displayName)
                }
                LabeledContent("Servings", value: "\(recipe.servings)")
                if let minutes = recipe.prepMinutes {
                    LabeledContent("Preparation Time", value: "\(minutes) min")
                }
            }

            nutritionSection(recipe)

            Section("Ingredients") {
                let lines = recipe.ingredientLines
                if lines.isEmpty {
                    Text("No ingredients").foregroundStyle(.secondary)
                } else {
                    ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                        Text(line.text)
                    }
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
                Text(nutrition.basis == .perServing ? "Entered per serving." : "Entered for the whole recipe.")
            }
        } else {
            Section("Nutrition") {
                Text("Not entered").foregroundStyle(.secondary)
            }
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
