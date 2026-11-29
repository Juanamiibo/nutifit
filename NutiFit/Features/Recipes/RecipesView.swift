import SwiftUI
import SwiftData

enum RecipeCategoryFilter: Hashable {
    case all
    case category(RecipeCategory)
    case favorites

    var label: String {
        switch self {
        case .all: return "All"
        case .category(let category): return category.label
        case .favorites: return "Favorites"
        }
    }

    var systemImage: String? {
        switch self {
        case .all: return nil
        case .category(let category): return category.systemImage
        case .favorites: return "heart.fill"
        }
    }

    static var chips: [RecipeCategoryFilter] {
        var result: [RecipeCategoryFilter] = [.all]
        result += RecipeCategory.allCases.map(RecipeCategoryFilter.category)
        result.append(.favorites)
        return result
    }
}

private enum RecipesSheet: Identifiable {
    case create, importHub(ImportHubView.Mode), creators, filters
    var id: String {
        switch self {
        case .create: return "create"
        case .importHub(let mode): return "import-\(mode)"
        case .creators: return "creators"
        case .filters: return "filters"
        }
    }
}

struct RecipesView: View {
    let profile: Profile
    @Environment(\.modelContext) private var context
    @Environment(SharedLibraryService.self) private var sync
    @Environment(ErrorCenter.self) private var errors
    @Query(sort: \Recipe.title) private var recipes: [Recipe]
    @Query private var favorites: [FavoriteRecipe]
    @State private var search = ""
    @State private var category: RecipeCategoryFilter = .all
    @State private var filter = RecipeFilter()
    @State private var hideDisliked = false
    @State private var sheet: RecipesSheet?
    @State private var pendingDeletion: Recipe?

    init(profile: Profile) {
        self.profile = profile
        let profileID = profile.id
        _favorites = Query(filter: #Predicate<FavoriteRecipe> { $0.profileID == profileID })
    }

    private var favoriteIDs: Set<UUID> { Set(favorites.map(\.recipeID)) }

    private var filtered: [Recipe] {
        let queryTokens = TextNormalizer.normalize(search).split(separator: " ").map(String.init)
        let favoriteIDs = favoriteIDs
        return recipes.filter { recipe in
            if !queryTokens.isEmpty, !queryTokens.allSatisfy({ recipe.searchText.contains($0) }) { return false }
            switch category {
            case .all: break
            case .category(let value): if !recipe.categories.contains(value) { return false }
            case .favorites: if !favoriteIDs.contains(recipe.id) { return false }
            }
            if !filter.matches(recipe.summary) { return false }
            if hideDisliked, !dislikedFoods(in: recipe).isEmpty { return false }
            return true
        }
    }

    private func dislikedFoods(in recipe: Recipe) -> [String] {
        PreferenceMatcher.dislikedFoods(profile.dislikedFoods, in: recipe.ingredientNames)
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(RecipeCategoryFilter.chips, id: \.self) { chip in
                                Chip(title: chip.label, systemImage: chip.systemImage, isSelected: category == chip) {
                                    withAnimation(.snappy) { category = chip }
                                }
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 4)
                    }
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                }

                if !sync.isConnected {
                    Section {
                        NavigationLink {
                            SharedLibraryView()
                        } label: {
                            Label {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Connect the Shared Library").font(.subheadline.weight(.semibold))
                                    Text("Choose the shared iCloud Drive folder so both iPhones see the same recipes.")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            } icon: {
                                Image(systemName: "folder.badge.person.crop")
                            }
                        }
                    }
                }

                if filter.isActive || hideDisliked {
                    Section {
                        HStack {
                            Label("\(filter.activeCount + (hideDisliked ? 1 : 0)) filters active", systemImage: "line.3.horizontal.decrease.circle.fill")
                            Spacer()
                            Button("Clear") {
                                filter = RecipeFilter()
                                hideDisliked = false
                            }
                        }
                        .font(.subheadline)
                    }
                }

                if filtered.isEmpty {
                    emptyState
                        .listRowBackground(Color.clear)
                } else {
                    Section {
                        ForEach(filtered) { recipe in
                            NavigationLink(value: recipe.id) {
                                RecipeRow(recipe: recipe, isFavorite: favoriteIDs.contains(recipe.id), disliked: dislikedFoods(in: recipe))
                            }
                            .swipeActions(edge: .leading) {
                                Button {
                                    toggleFavorite(recipe)
                                } label: {
                                    Label(favoriteIDs.contains(recipe.id) ? "Unfavorite" : "Favorite", systemImage: favoriteIDs.contains(recipe.id) ? "heart.slash" : "heart")
                                }
                                .tint(.pink)
                            }
                            .swipeActions(edge: .trailing) {
                                Button(role: .destructive) { pendingDeletion = recipe } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                            }
                        }
                    } footer: {
                        Text("\(filtered.count) of \(recipes.count) recipes")
                    }
                }
            }
            .listStyle(.insetGrouped)
            .searchable(text: $search, prompt: "Search recipes or ingredients")
            .navigationTitle("Recipes")
            .navigationDestination(for: UUID.self) { id in
                RecipeDetailView(recipeID: id, profile: profile)
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { sheet = .filters } label: {
                        Image(systemName: filter.isActive || hideDisliked ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
                    }
                    .accessibilityLabel("Filters")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button { sheet = .create } label: { Label("New Recipe", systemImage: "square.and.pencil") }
                        Divider()
                        Button { sheet = .importHub(.link) } label: { Label("Import from Link", systemImage: "link") }
                        Button { sheet = .importHub(.document) } label: { Label("Import Document", systemImage: "doc") }
                        Button { sheet = .importHub(.text) } label: { Label("Paste Text", systemImage: "doc.on.clipboard") }
                        Divider()
                        Button { sheet = .creators } label: { Label("Creators", systemImage: "person.2") }
                    } label: {
                        Image(systemName: "plus.circle.fill").font(.title3)
                    }
                    .accessibilityLabel("Add recipe")
                }
            }
            .sheet(item: $sheet) { sheet in
                switch sheet {
                case .create: RecipeEditorView(mode: .create, profile: profile)
                case .importHub(let mode): ImportHubView(profile: profile, initialMode: mode)
                case .creators: CreatorsView(profile: profile)
                case .filters: RecipeFilterSheet(filter: $filter, hideDisliked: $hideDisliked, hasDislikedFoods: !profile.dislikedFoods.isEmpty)
                }
            }
            .confirmationDialog(
                "Delete “\(pendingDeletion?.title ?? "")”?",
                isPresented: Binding(get: { pendingDeletion != nil }, set: { if !$0 { pendingDeletion = nil } }),
                titleVisibility: .visible
            ) {
                Button("Delete Recipe", role: .destructive) {
                    if let recipe = pendingDeletion { delete(recipe) }
                }
                Button("Cancel", role: .cancel) { pendingDeletion = nil }
            } message: {
                Text(sync.isConnected
                     ? "It will be removed from the shared library on both iPhones. Diary entries already logged are kept. This can’t be undone."
                     : "Diary entries already logged are kept. This can’t be undone.")
            }
        }
    }

    @ViewBuilder
    private var emptyState: some View {
        if recipes.isEmpty {
            ContentUnavailableView {
                Label("No Recipes Yet", systemImage: "book")
            } description: {
                Text("Create a recipe or import one from a website, a social post or a document.")
            } actions: {
                Button("New Recipe") { sheet = .create }
                    .buttonStyle(.borderedProminent)
                Button("Import Recipe") { sheet = .importHub(.link) }
            }
        } else if category == .favorites && favoriteIDs.isEmpty {
            ContentUnavailableView("No Favorites", systemImage: "heart", description: Text("Swipe right on a recipe or tap the heart to add it to your favorites."))
        } else {
            ContentUnavailableView.search(text: search)
        }
    }

    private func toggleFavorite(_ recipe: Recipe) {
        errors.attempt("Favorite") {
            try RecipeRepository(context: context, sync: sync).toggleFavorite(recipe.id, profileID: profile.id)
        }
    }

    private func delete(_ recipe: Recipe) {
        errors.attempt("Delete recipe") {
            try RecipeRepository(context: context, sync: sync).delete(recipe)
        }
        pendingDeletion = nil
    }
}

struct RecipeRow: View {
    let recipe: Recipe
    var isFavorite: Bool
    var disliked: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(recipe.title)
                    .font(.headline)
                    .lineLimit(2)
                Spacer(minLength: 8)
                if isFavorite {
                    Image(systemName: "heart.fill").foregroundStyle(.pink).accessibilityLabel("Favorite")
                }
            }
            MacroLine(macros: recipe.perServing, compact: true)
            HStack(spacing: 10) {
                NutritionStatusBadge(status: recipe.status, isManual: recipe.isManualNutrition)
                if let time = Formatting.minutes(recipe.prepMinutes) {
                    Label(time, systemImage: "clock").font(.caption).foregroundStyle(.secondary)
                }
                if recipe.categories.contains(.thermomix) {
                    Label("Thermomix", systemImage: RecipeCategory.thermomix.systemImage).font(.caption).foregroundStyle(.secondary)
                }
            }
            .labelStyle(.titleAndIcon)
            if !disliked.isEmpty {
                Label("Contains: \(disliked.joined(separator: ", "))", systemImage: "hand.thumbsdown")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
        }
        .padding(.vertical, 2)
    }
}

struct RecipeFilterSheet: View {
    @Binding var filter: RecipeFilter
    @Binding var hideDisliked: Bool
    var hasDislikedFoods: Bool
    @Environment(\.dismiss) private var dismiss

    private let timeOptions = [15, 30, 45, 60, 90, 120]

    var body: some View {
        NavigationStack {
            Form {
                rangeSection("Calories per serving", unit: "kcal", range: $filter.calories)
                rangeSection("Protein per serving", unit: "g", range: $filter.protein)
                rangeSection("Carbohydrates per serving", unit: "g", range: $filter.carbohydrates)
                rangeSection("Fat per serving", unit: "g", range: $filter.fat)
                Section("Preparation Time") {
                    Picker("Maximum", selection: $filter.maxPrepMinutes) {
                        Text("Any").tag(Int?.none)
                        ForEach(timeOptions, id: \.self) { minutes in
                            Text(Formatting.minutes(minutes) ?? "").tag(Int?.some(minutes))
                        }
                    }
                }
                Section("Meal Type") {
                    ForEach(MealType.allCases) { meal in
                        Toggle(isOn: Binding(
                            get: { filter.mealTypes.contains(meal) },
                            set: { isOn in
                                if isOn { filter.mealTypes.insert(meal) } else { filter.mealTypes.remove(meal) }
                            }
                        )) {
                            Label(meal.label, systemImage: meal.systemImage)
                        }
                    }
                }
                if hasDislikedFoods {
                    Section {
                        Toggle("Hide recipes with foods I don’t like", isOn: $hideDisliked)
                    }
                }
                Section {
                    Button("Reset Filters", role: .destructive) {
                        filter = RecipeFilter()
                        hideDisliked = false
                    }
                } footer: {
                    Text("Filters combine. Recipes without nutrition data or time don’t match an active filter.")
                }
            }
            .navigationTitle("Filters")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func rangeSection(_ title: String, unit: String, range: Binding<ValueRange>) -> some View {
        Section(title) {
            DecimalField(title: "Minimum", value: range.minimum, unit: unit)
            DecimalField(title: "Maximum", value: range.maximum, unit: unit)
        }
    }
}
