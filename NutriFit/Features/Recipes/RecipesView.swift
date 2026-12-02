import SwiftUI
import SwiftData
import NutriFitCore
import NutriFitData

/// The shared recipe library: scope chips, search, filters, list.
struct RecipesView: View {
    let profile: Profile
    @Environment(\.modelContext) private var context
    @Query private var recipes: [Recipe]
    @State private var filter = RecipeFilter()
    @State private var isCreating = false
    @State private var isFiltering = false
    @State private var pendingDeletion: Recipe?
    @State private var error: NutriFitError?

    var body: some View {
        NavigationStack {
            content
                .navigationTitle("Recipes")
                .searchable(text: $filter.searchText, prompt: "Search recipes or ingredients")
                .safeAreaInset(edge: .top, spacing: 0) {
                    ScopeBar(selection: $filter.scope)
                }
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button {
                            isFiltering = true
                        } label: {
                            Label(
                                "Filters",
                                systemImage: filter.activeFilterCount > 0
                                    ? "line.3.horizontal.decrease.circle.fill"
                                    : "line.3.horizontal.decrease.circle"
                            )
                        }
                        .accessibilityIdentifier("filtersButton")
                    }
                    ToolbarItem(placement: .primaryAction) {
                        Button {
                            isCreating = true
                        } label: {
                            Label("New Recipe", systemImage: "plus")
                        }
                        .accessibilityIdentifier("newRecipeButton")
                    }
                }
                .navigationDestination(for: UUID.self) { id in
                    RecipeDetailView(recipeID: id)
                }
                .sheet(isPresented: $isCreating) {
                    RecipeEditorView(mode: .create)
                }
                .sheet(isPresented: $isFiltering) {
                    RecipeFilterView(filter: $filter)
                }
                .confirmationDialog(
                    "Delete Recipe?",
                    isPresented: isConfirmingDeletion,
                    titleVisibility: .visible,
                    presenting: pendingDeletion
                ) { recipe in
                    Button("Delete", role: .destructive) { delete(recipe) }
                    Button("Cancel", role: .cancel) {}
                } message: { recipe in
                    Text("“\(recipe.title)” will be deleted from the recipe library.")
                }
                .errorAlert($error)
        }
    }

    @ViewBuilder
    private var content: some View {
        let visible = recipes.matching(filter)
        if recipes.isEmpty {
            ContentUnavailableView {
                Label("No Recipes Yet", systemImage: "book")
            } description: {
                Text("Recipes you add are kept in a library for both profiles.")
            } actions: {
                Button("New Recipe") { isCreating = true }
                    .buttonStyle(.borderedProminent)
            }
        } else if visible.isEmpty {
            ContentUnavailableView {
                Label("No Matching Recipes", systemImage: "magnifyingglass")
            } description: {
                Text("Try a different search, category or filter.")
            } actions: {
                if filter.activeFilterCount > 0 {
                    Button("Clear Filters") { filter.clearFilters() }
                }
            }
        } else {
            List(visible) { recipe in
                NavigationLink(value: recipe.id) {
                    RecipeRow(recipe: recipe, disliked: profile.dislikedList)
                }
                .swipeActions(edge: .trailing) {
                    Button("Delete", systemImage: "trash", role: .destructive) {
                        pendingDeletion = recipe
                    }
                }
                .swipeActions(edge: .leading) {
                    Button(
                        recipe.isFavorite ? "Unfavorite" : "Favorite",
                        systemImage: recipe.isFavorite ? "star.slash" : "star"
                    ) {
                        toggleFavorite(recipe)
                    }
                    .tint(.yellow)
                }
            }
        }
    }

    private var isConfirmingDeletion: Binding<Bool> {
        Binding(
            get: { pendingDeletion != nil },
            set: { if !$0 { pendingDeletion = nil } }
        )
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
        } catch {
            self.error = NutriFitError(error, operation: "delete the recipe")
        }
    }
}

/// Horizontal chips: All, Favorites and the four categories.
private struct ScopeBar: View {
    @Binding var selection: RecipeScope

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(RecipeScope.allScopes) { scope in
                    Button {
                        selection = scope
                    } label: {
                        Text(scope.displayName)
                            .font(.subheadline.weight(.medium))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                            .foregroundStyle(selection == scope ? Color.white : Color.primary)
                            .background(
                                Capsule().fill(selection == scope ? Color.accentColor : Color(.tertiarySystemFill))
                            )
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("scope-\(scope.id)")
                    .accessibilityAddTraits(selection == scope ? .isSelected : [])
                }
            }
            .padding(.horizontal)
            .padding(.vertical, 8)
        }
        .background(.bar)
    }
}

/// One recipe in the list: title, key nutrition per serving, time, favorite star.
struct RecipeRow: View {
    let recipe: Recipe
    var disliked: [String] = []

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 3) {
                Text(recipe.title)
                    .font(.body.weight(.medium))
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                let matches = recipe.dislikedMatches(disliked)
                if !matches.isEmpty {
                    Text("Contains: \(matches.joined(separator: ", "))")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }
            Spacer()
            if recipe.isFavorite {
                Image(systemName: "star.fill")
                    .foregroundStyle(.yellow)
                    .accessibilityLabel("Favorite")
            }
        }
    }

    private var subtitle: String {
        var parts: [String] = []
        if let perServing = recipe.facts.nutritionPerServing {
            parts.append(NutritionFormat.kcal(perServing.energyKcal))
            parts.append("\(NutritionFormat.grams(perServing.protein)) protein")
            if recipe.appliedCalculationStatus == .partial {
                parts.append("Partial")
            }
        } else {
            parts.append("No nutrition data")
        }
        if let minutes = recipe.prepMinutes {
            parts.append("\(minutes) min")
        }
        return parts.joined(separator: " · ")
    }
}
