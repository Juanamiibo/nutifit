import SwiftUI
import SwiftData
import NutriFitCore
import NutriFitData

/// Match one ingredient to a food: local catalog, Open Food Facts (online, on
/// request) or values typed manually. Nothing is matched automatically.
struct IngredientLinkView: View {
    let ingredient: RecipeIngredient

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var query: String
    @State private var onlineResults: [Food] = []
    @State private var isSearchingOnline = false
    @State private var onlineMessage: String?
    @State private var weightText = ""
    @State private var error: NutriFitError?

    init(ingredient: RecipeIngredient) {
        self.ingredient = ingredient
        _query = State(initialValue: ingredient.name)
    }

    var body: some View {
        NavigationStack {
            List {
                currentSection
                weightSection
                catalogSection
                onlineSection
                Section {
                    NavigationLink("Enter Values Manually") {
                        ManualFoodView(ingredientName: ingredient.name) { food in
                            select(food)
                        }
                    }
                } footer: {
                    Text("Use the values on the package label if the food is not listed.")
                }
            }
            .navigationTitle("Match Ingredient")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search foods")
            .onChange(of: query) {
                onlineResults = []
                onlineMessage = nil
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .errorAlert($error)
        }
    }

    // MARK: Sections

    private var currentSection: some View {
        Section {
            Text(ingredient.line.text)
                .font(.headline)
            if let food = ingredient.food {
                LabeledContent("Matched", value: food.name)
                ResultPreview(nutrition: ingredient.nutrition)
                Button("Remove Match", role: .destructive) {
                    select(nil)
                }
            } else {
                Text("Not matched yet. Choose the food that best describes this ingredient, including whether it is raw or cooked.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
    }

    /// Lets the user supply the missing weight of a piece or slice.
    @ViewBuilder
    private var weightSection: some View {
        if let food = ingredient.food, case .pending(let reason) = ingredient.nutrition,
           reason == .needsPieceWeight || reason == .needsSliceWeight {
            let isSlice = reason == .needsSliceWeight
            Section {
                InputRow(title: isSlice ? "Weight of One Slice" : "Weight of One Piece", unit: "g", text: $weightText)
                Button("Save Weight") {
                    saveWeight(for: food, isSlice: isSlice)
                }
            } footer: {
                Text("Or edit the recipe and write this ingredient in grams.")
            }
        }
    }

    private var catalogSection: some View {
        let results = FoodCatalog.search(query)
        return Section {
            if results.isEmpty {
                Text("No matches in the local catalog.")
                    .foregroundStyle(.secondary)
            }
            ForEach(results) { food in
                FoodResultRow(food: food, line: ingredient.line) { select(food) }
            }
        } header: {
            Text("Local Catalog")
        } footer: {
            Text("Values from USDA FoodData Central, per 100 g. Works offline.")
        }
    }

    private var onlineSection: some View {
        Section {
            if isSearchingOnline {
                HStack {
                    ProgressView()
                    Text("Searching…").foregroundStyle(.secondary)
                }
            } else if onlineResults.isEmpty {
                Button {
                    searchOnline()
                } label: {
                    Label("Search Open Food Facts", systemImage: "globe")
                }
                .disabled(query.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            if let onlineMessage {
                Text(onlineMessage)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            ForEach(onlineResults) { food in
                FoodResultRow(food: food, line: ingredient.line) { select(food) }
            }
        } header: {
            Text("Open Food Facts")
        } footer: {
            Text("Packaged products, community data. Needs an internet connection. Check the values against the label.")
        }
    }

    // MARK: Actions

    private func select(_ food: Food?) {
        do {
            try RecipeStore(context: context).link(ingredient, to: food)
            dismiss()
        } catch {
            self.error = NutriFitError(error, operation: "save the food match")
        }
    }

    private func saveWeight(for food: Food, isSlice: Bool) {
        do {
            guard let grams = try NumberInput.decimal(weightText, field: "Weight"), grams > 0 else {
                throw NutriFitError.invalidInput(field: "Weight", reason: "Enter a weight greater than 0 g.")
            }
            var updated = food
            if isSlice {
                updated.sliceGrams = grams
            } else {
                updated.pieceGrams = grams
                updated.pieceLabel = "1 piece (entered manually)"
            }
            try RecipeStore(context: context).link(ingredient, to: updated)
        } catch {
            self.error = NutriFitError(error, operation: "save the weight")
        }
    }

    private func searchOnline() {
        let term = query
        isSearchingOnline = true
        onlineMessage = nil
        Task {
            do {
                let results = try await OpenFoodFactsClient.search(term)
                onlineResults = results
                onlineMessage = results.isEmpty ? "No products with complete nutrition data found." : nil
            } catch {
                onlineMessage = NutriFitError(error, operation: "search Open Food Facts").errorDescription
            }
            isSearchingOnline = false
        }
    }
}

/// One food in the results: name, state, energy, source, and what this
/// ingredient would contribute with it.
private struct FoodResultRow: View {
    let food: Food
    let line: IngredientLine
    let onSelect: () -> Void

    var body: some View {
        Button(action: onSelect) {
            VStack(alignment: .leading, spacing: 3) {
                Text(food.name)
                    .foregroundStyle(.primary)
                Text("\(food.state == .unspecified ? "" : food.state.displayName + " · ")\(food.energySummary)")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                ResultPreview(nutrition: NutritionEngine.nutrition(of: line, food: food))
            }
        }
    }
}

/// "= 180 kcal for this ingredient" or why it cannot be calculated.
struct ResultPreview: View {
    let nutrition: IngredientNutrition

    var body: some View {
        switch nutrition {
        case .calculated(let nutrients, let estimated):
            Text("\(estimated ? "≈ " : "= ")\(NutritionFormat.kcal(nutrients.energyKcal)) for this ingredient")
                .font(.caption)
                .foregroundStyle(.tint)
        case .pending(let reason):
            Label(reason.message, systemImage: "exclamationmark.circle")
                .font(.caption)
                .foregroundStyle(.orange)
        }
    }
}
