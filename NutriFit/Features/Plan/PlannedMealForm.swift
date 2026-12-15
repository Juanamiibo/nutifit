import SwiftUI
import SwiftData
import NutriFitCore
import NutriFitData

/// Choose a library recipe to plan for a day, then its meal and servings.
struct PlanRecipePicker: View {
    let profileID: UUID
    let day: DayKey

    @Environment(\.dismiss) private var dismiss
    @Query private var recipes: [Recipe]
    @State private var query = ""

    var body: some View {
        var filter = RecipeFilter()
        filter.searchText = query
        let visible = recipes.matching(filter)
        return NavigationStack {
            List {
                if recipes.isEmpty {
                    Text("The recipe library is empty. Add recipes in the Recipes tab first.")
                        .foregroundStyle(.secondary)
                }
                ForEach(visible) { recipe in
                    NavigationLink(value: recipe.id) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(recipe.title)
                            if !recipe.meals.isEmpty {
                                Text(MealTags.displayText(recipe.meals))
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search recipes")
            .navigationTitle("Plan a Recipe")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .navigationDestination(for: UUID.self) { id in
                if let recipe = recipes.first(where: { $0.id == id }) {
                    PlannedMealForm(profileID: profileID, mode: .new(recipe, day)) { dismiss() }
                }
            }
        }
    }
}

/// Day, meal and servings of a planned recipe, new or already in the plan.
struct PlannedMealForm: View {
    enum Mode {
        case new(Recipe, DayKey)
        case edit(PlannedMeal)
    }

    let profileID: UUID
    let mode: Mode
    let onDone: () -> Void

    @Environment(\.modelContext) private var context
    @State private var day: DayKey
    @State private var mealType: MealType
    @State private var servings: Int
    @State private var error: NutriFitError?

    init(profileID: UUID, mode: Mode, onDone: @escaping () -> Void) {
        self.profileID = profileID
        self.mode = mode
        self.onDone = onDone
        switch mode {
        case .new(let recipe, let day):
            _day = State(initialValue: day)
            _mealType = State(initialValue: MealTags.sorted(recipe.meals).first ?? .dinner)
            // The whole recipe: what is usually cooked, and so bought.
            _servings = State(initialValue: min(recipe.servings, PlanRules.servingsRange.upperBound))
        case .edit(let meal):
            _day = State(initialValue: meal.day ?? DayKey.today())
            _mealType = State(initialValue: meal.mealType)
            _servings = State(initialValue: meal.servings)
        }
    }

    var body: some View {
        Form {
            Section {
                Text(title).font(.headline)
                DatePicker("Day", selection: dateBinding, displayedComponents: .date)
                Picker("Meal", selection: $mealType) {
                    ForEach(MealType.allCases) { meal in
                        Text(meal.displayName).tag(meal)
                    }
                }
            }
            Section {
                Stepper("Cook: \(PlanRules.servingsText(servings))", value: $servings, in: PlanRules.servingsRange)
                    .accessibilityIdentifier("planServings")
            } footer: {
                Text("The shopping list buys ingredients for these servings. Go down to 0 for leftovers of something already cooked: nothing is bought again.")
            }
            if case .edit(let meal) = mode {
                Section {
                    Button("Remove from Plan", role: .destructive) {
                        perform { try $0.delete(meal) }
                    }
                }
            }
        }
        .navigationTitle(isNew ? "Plan a Recipe" : "Planned Meal")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Save", action: save)
                    .accessibilityIdentifier("savePlannedMeal")
            }
        }
        .errorAlert($error)
    }

    private var isNew: Bool {
        if case .new = mode { return true }
        return false
    }

    private var title: String {
        switch mode {
        case .new(let recipe, _): recipe.title
        case .edit(let meal): meal.recipeTitle
        }
    }

    private var dateBinding: Binding<Date> {
        Binding(
            get: { day.startDate() },
            set: { day = DayKey(date: $0) }
        )
    }

    private func save() {
        perform { store in
            switch mode {
            case .new(let recipe, _):
                _ = try store.add(recipe, servings: servings, mealType: mealType, on: day)
            case .edit(let meal):
                try store.update(meal, servings: servings, mealType: mealType, day: day)
            }
        }
    }

    private func perform(_ change: (PlanStore) throws -> Void) {
        do {
            try change(PlanStore(context: context, profileID: profileID))
            onDone()
        } catch {
            self.error = NutriFitError(error, operation: "save the plan")
        }
    }
}
