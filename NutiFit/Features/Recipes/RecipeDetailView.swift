import SwiftUI
import SwiftData

struct RecipeDetailView: View {
    let recipeID: UUID
    let profile: Profile
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(LibrarySyncService.self) private var sync
    @Environment(ErrorCenter.self) private var errors
    @Query private var matches: [Recipe]
    @Query private var favorites: [FavoriteRecipe]
    @State private var displayServings: Double?
    @State private var showingEditor = false
    @State private var showingLog = false
    @State private var confirmDelete = false

    init(recipeID: UUID, profile: Profile) {
        self.recipeID = recipeID
        self.profile = profile
        let profileID = profile.id
        _matches = Query(filter: #Predicate<Recipe> { $0.id == recipeID })
        _favorites = Query(filter: #Predicate<FavoriteRecipe> { $0.profileID == profileID && $0.recipeID == recipeID })
    }

    var body: some View {
        if let recipe = matches.first {
            content(recipe: recipe, recipeContent: recipe.content)
        } else {
            ContentUnavailableView("Recipe Not Available", systemImage: "book.closed",
                                   description: Text("It may have been deleted, possibly on the other iPhone."))
        }
    }

    private func content(recipe: Recipe, recipeContent: RecipeContent) -> some View {
        let nutrition = NutritionEngine.effective(recipeContent)
        let baseServings = recipeContent.servings ?? 1
        let shownServings = displayServings ?? baseServings
        let scale = shownServings / baseServings
        let isFavorite = !favorites.isEmpty

        return List {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    Text(recipeContent.title).font(.title2.bold())
                    if !recipeContent.summary.isEmpty {
                        Text(recipeContent.summary).foregroundStyle(.secondary)
                    }
                    FlowLayout(spacing: 6) {
                        if let time = Formatting.minutes(recipeContent.prepMinutes) {
                            InfoTag(text: time, systemImage: "clock")
                        }
                        if let servings = recipeContent.servings {
                            InfoTag(text: "\(Formatting.quantity(servings)) servings", systemImage: "person.2")
                        }
                        ForEach(recipeContent.categories) { InfoTag(text: $0.label, systemImage: $0.systemImage) }
                        ForEach(recipeContent.mealTypes) { InfoTag(text: $0.label, systemImage: $0.systemImage) }
                    }
                }
                .padding(.vertical, 4)
            }

            Section {
                HStack {
                    Text("Per serving").font(.headline)
                    Spacer()
                    NutritionStatusBadge(status: nutrition.status, isManual: nutrition.isManual)
                }
                if let perServing = nutrition.perServing {
                    MacroGrid(macros: perServing)
                    if nutrition.status == .partial {
                        Label("Partial: these values only include ingredients with nutrition data. The real values are higher.", systemImage: "exclamationmark.triangle")
                            .font(.footnote)
                            .foregroundStyle(NutritionStatus.partial.color)
                    }
                    if shownServings != 1 {
                        LabeledContent("For \(Formatting.quantity(shownServings)) servings") {
                            MacroLine(macros: perServing.scaled(by: shownServings), compact: true)
                        }
                    }
                } else {
                    Text("Add the number of servings to see values per serving.").foregroundStyle(.secondary)
                }
                if !nutrition.isManual {
                    ForEach(nutrition.ingredientsNeedingReview) { evaluation in
                        Label {
                            VStack(alignment: .leading) {
                                Text(evaluation.name).font(.subheadline.weight(.medium))
                                Text(evaluation.issue?.message ?? "Needs review").font(.caption).foregroundStyle(.secondary)
                            }
                        } icon: {
                            Image(systemName: "exclamationmark.circle.fill").foregroundStyle(.red)
                        }
                    }
                    if !nutrition.estimatedIngredients.isEmpty {
                        Text("Estimated: \(nutrition.estimatedIngredients.map(\.name).joined(separator: ", ")) (typical weights or density).")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            } header: {
                Text("Nutrition")
            } footer: {
                Text(nutrition.status.explanation)
            }

            Section {
                Stepper(value: Binding(get: { shownServings }, set: { displayServings = $0 }), in: 0.5...100, step: 0.5) {
                    Text("Amounts for \(Formatting.quantity(shownServings)) servings")
                }
                ForEach(recipeContent.ingredients) { ingredient in
                    HStack(alignment: .firstTextBaseline) {
                        Text(scaledAmount(ingredient, scale: scale))
                            .font(.subheadline.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .frame(minWidth: 70, alignment: .leading)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(ingredient.name)
                            if let food = ingredient.food {
                                Text("\(food.displayName) · \(food.state.label)").font(.caption).foregroundStyle(.secondary)
                            }
                            if let note = ingredient.note {
                                Text(note).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            } header: {
                Text("Ingredients")
            }

            if !recipeContent.steps.isEmpty {
                Section("Preparation") {
                    ForEach(Array(recipeContent.steps.enumerated()), id: \.offset) { index, step in
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            Text("\(index + 1)").font(.headline).foregroundStyle(.secondary)
                            Text(step)
                        }
                    }
                }
            }

            Section("Source") {
                LabeledContent("Origin", value: recipeContent.source.platform.label)
                if let name = recipeContent.source.name { LabeledContent("Name", value: name) }
                if let author = recipeContent.source.author { LabeledContent("Author", value: author) }
                if let urlString = recipeContent.source.url, let url = URL(string: urlString) {
                    Button { openURL(url) } label: {
                        Label("Open Original", systemImage: "safari")
                    }
                }
                if recipe.isInSharedZone {
                    Label("In a library shared with you", systemImage: "person.2.fill").foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle(recipeContent.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button {
                    errors.attempt("Favorite") {
                        try RecipeRepository(context: context, sync: sync).toggleFavorite(recipe.id, profileID: profile.id)
                    }
                } label: {
                    Image(systemName: isFavorite ? "heart.fill" : "heart")
                        .foregroundStyle(isFavorite ? Color.pink : Color.accentColor)
                }
                .accessibilityLabel(isFavorite ? "Remove from favorites" : "Add to favorites")

                Menu {
                    Button { showingLog = true } label: { Label("Log to Diary", systemImage: "plus.circle") }
                    Button { showingEditor = true } label: { Label("Edit", systemImage: "pencil") }
                    Divider()
                    Button(role: .destructive) { confirmDelete = true } label: { Label("Delete", systemImage: "trash") }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .accessibilityLabel("More")
            }
        }
        .safeAreaInset(edge: .bottom) {
            Button { showingLog = true } label: {
                Label("Log to Diary", systemImage: "plus.circle.fill")
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .fontWeight(.semibold)
            }
            .buttonStyle(.borderedProminent)
            .padding(.horizontal)
            .padding(.bottom, 8)
        }
        .sheet(isPresented: $showingEditor) {
            RecipeEditorView(mode: .edit(recipe), profile: profile)
        }
        .sheet(isPresented: $showingLog) {
            LogRecipeSheet(recipe: recipe, profile: profile)
        }
        .confirmationDialog("Delete “\(recipeContent.title)”?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete Recipe", role: .destructive) {
                let deleted = errors.attempt("Delete recipe") {
                    try RecipeRepository(context: context, sync: sync).delete(recipe)
                }
                if deleted { dismiss() }
            }
        } message: {
            Text("If the library is shared, the recipe is removed for everyone. Diary entries already logged are kept. This can’t be undone.")
        }
    }

    private func scaledAmount(_ ingredient: RecipeIngredient, scale: Double) -> String {
        guard let quantity = ingredient.quantity else { return ingredient.note ?? "—" }
        var scaled = ingredient
        scaled.quantity = quantity * scale
        return scaled.amountDescription
    }
}

private struct InfoTag: View {
    var text: String
    var systemImage: String

    var body: some View {
        Label(text, systemImage: systemImage)
            .font(.caption.weight(.medium))
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Color(.tertiarySystemFill), in: Capsule())
    }
}

/// Logs a portion of a recipe (servings, or grams when the dish weight is known).
struct LogRecipeSheet: View {
    let recipe: Recipe
    let profile: Profile
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(ErrorCenter.self) private var errors
    @Environment(AppServices.self) private var services
    @State private var meal: MealType = .suggested(for: Date())
    @State private var date = Date()
    @State private var quantity: Double? = 1
    @State private var unit: MeasurementUnit = .serving

    var body: some View {
        let snapshot = RecipeSnapshot(recipeID: recipe.id, content: recipe.content)
        let item = LoggedItem.recipe(snapshot)
        NavigationStack {
            Form {
                Section {
                    Text(recipe.title).font(.headline)
                    Picker("Meal", selection: $meal) {
                        ForEach(MealType.allCases) { Label($0.label, systemImage: $0.systemImage).tag($0) }
                    }
                    DatePicker("Date & time", selection: $date)
                }
                Section("Amount") {
                    AmountInput(item: item, quantity: $quantity, unit: $unit)
                }
            }
            .navigationTitle("Log Recipe")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        guard let quantity else { return }
                        let ok = errors.attempt("Log recipe") {
                            _ = try DiaryRepository(context: context).log(item, quantity: quantity, unit: unit, meal: meal, at: date, profileID: profile.id)
                        }
                        if ok {
                            services.refreshNotifications(profile: profile, context: context)
                            dismiss()
                        }
                    }
                    .disabled(quantity == nil)
                }
            }
            .errorAlert(errors)
        }
    }
}
