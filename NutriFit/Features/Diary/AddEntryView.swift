import SwiftUI
import SwiftData
import NutriFitCore
import NutriFitData

/// Something that can be logged: what it is called and where its values come from.
struct LogTarget: Hashable {
    let name: String
    let source: DiaryItemSource
}

/// Choose what to add to a meal: a food, a library recipe or a custom meal.
struct AddEntryView: View {
    enum Kind: String, CaseIterable, Identifiable {
        case foods = "Foods"
        case recipes = "Recipes"
        case custom = "Custom"
        var id: String { rawValue }
    }

    let profileID: UUID
    let day: DayKey
    let mealType: MealType

    @Environment(\.dismiss) private var dismiss
    @State private var kind: Kind = .foods
    @State private var query = ""
    @State private var path: [LogTarget] = []

    var body: some View {
        NavigationStack(path: $path) {
            VStack(spacing: 0) {
                Picker("Type", selection: $kind) {
                    ForEach(Kind.allCases) { kind in
                        Text(kind.rawValue).tag(kind)
                    }
                }
                .pickerStyle(.segmented)
                .padding([.horizontal, .bottom])

                switch kind {
                case .foods:
                    FoodPicker(query: $query) { path.append($0) }
                case .recipes:
                    RecipePicker(query: query) { path.append($0) }
                case .custom:
                    CustomMealForm(profileID: profileID, day: day, mealType: mealType) { dismiss() }
                }
            }
            .searchable(
                text: $query,
                placement: .navigationBarDrawer(displayMode: .always),
                prompt: kind == .recipes ? "Search recipes" : "Search foods"
            )
            .navigationTitle("Add to \(mealType.displayName)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .navigationDestination(for: LogTarget.self) { target in
                AmountView(target: target, profileID: profileID, day: day, mealType: mealType) {
                    dismiss()
                }
            }
        }
    }
}

/// Local catalog results, Open Food Facts on request, and manual values.
private struct FoodPicker: View {
    @Binding var query: String
    let onPick: (LogTarget) -> Void

    @State private var onlineResults: [Food] = []
    @State private var onlineMessage: String?
    @State private var isSearchingOnline = false

    var body: some View {
        let results = FoodCatalog.search(query)
        List {
            if query.trimmingCharacters(in: .whitespaces).isEmpty {
                Text("Search for a food, for example “chicken”, “arroz” or “yogur”.")
                    .foregroundStyle(.secondary)
            } else {
                Section("Local Catalog") {
                    if results.isEmpty {
                        Text("No matches in the local catalog.").foregroundStyle(.secondary)
                    }
                    ForEach(results) { food in
                        foodButton(food)
                    }
                }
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
                    }
                    if let onlineMessage {
                        Text(onlineMessage).font(.subheadline).foregroundStyle(.secondary)
                    }
                    ForEach(onlineResults) { food in
                        foodButton(food)
                    }
                } header: {
                    Text("Open Food Facts")
                } footer: {
                    Text("Packaged products, community data. Needs an internet connection.")
                }
            }
            Section {
                NavigationLink("Enter Values Manually") {
                    ManualFoodView(ingredientName: query) { food in
                        onPick(LogTarget(name: food.name, source: .food(food)))
                    }
                }
            }
        }
        .onChange(of: query) {
            onlineResults = []
            onlineMessage = nil
        }
    }

    private func foodButton(_ food: Food) -> some View {
        Button {
            onPick(LogTarget(name: food.name, source: .food(food)))
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(food.name).foregroundStyle(.primary)
                Text("\(food.state == .unspecified ? "" : food.state.displayName + " · ")\(food.energySummary)")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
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

/// Library recipes. Only recipes with nutrition can be logged.
private struct RecipePicker: View {
    let query: String
    let onPick: (LogTarget) -> Void
    @Query private var recipes: [Recipe]

    var body: some View {
        var filter = RecipeFilter()
        filter.searchText = query
        let visible = recipes.matching(filter)
        return List {
            if recipes.isEmpty {
                Text("The recipe library is empty.").foregroundStyle(.secondary)
            }
            ForEach(visible) { recipe in
                let perServing = recipe.facts.nutritionPerServing
                Button {
                    if let perServing {
                        onPick(LogTarget(
                            name: recipe.title,
                            source: .recipe(id: recipe.id, title: recipe.title, perServing: perServing, status: recipe.appliedCalculationStatus)
                        ))
                    }
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(recipe.title).foregroundStyle(.primary)
                        Text(perServing.map { "\(NutritionFormat.kcal($0.energyKcal)) per serving" } ?? "No nutrition data — add it in Recipes first")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                .disabled(perServing == nil)
            }
        }
    }
}

/// A meal typed directly: name and the values of one serving.
private struct CustomMealForm: View {
    let profileID: UUID
    let day: DayKey
    let mealType: MealType
    let onDone: () -> Void

    @Environment(\.modelContext) private var context
    @State private var name = ""
    @State private var energyKcal = ""
    @State private var protein = ""
    @State private var carbohydrates = ""
    @State private var fat = ""
    @State private var error: NutriFitError?

    var body: some View {
        Form {
            Section {
                TextField("Name, for example “Restaurant lunch”", text: $name)
                    .accessibilityIdentifier("customMealName")
            }
            Section("Nutrition") {
                InputRow(title: "Calories", unit: "kcal", text: $energyKcal, identifier: "customCalories")
                InputRow(title: "Protein", unit: "g", text: $protein, identifier: "customProtein")
                InputRow(title: "Carbohydrates", unit: "g", text: $carbohydrates, identifier: "customCarbohydrates")
                InputRow(title: "Fat", unit: "g", text: $fat, identifier: "customFat")
            }
            Section {
                Button("Add to \(mealType.displayName)", action: add)
                    .accessibilityIdentifier("addCustomMealButton")
            }
        }
        .errorAlert($error)
    }

    private func add() {
        do {
            guard let kcal = try NumberInput.decimal(energyKcal, field: "Calories"),
                  let protein = try NumberInput.decimal(protein, field: "Protein"),
                  let carbohydrates = try NumberInput.decimal(carbohydrates, field: "Carbohydrates"),
                  let fat = try NumberInput.decimal(fat, field: "Fat") else {
                throw NutriFitError.invalidInput(field: "Nutrition", reason: "Enter calories, protein, carbohydrates and fat.")
            }
            try DiaryStore(context: context, profileID: profileID).add(
                name: name,
                mealType: mealType,
                nutrients: Nutrients(energyKcal: kcal, protein: protein, carbohydrates: carbohydrates, fat: fat),
                on: day
            )
            onDone()
        } catch {
            self.error = NutriFitError(error, operation: "add the meal")
        }
    }
}
