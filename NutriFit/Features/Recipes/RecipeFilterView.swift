import SwiftUI
import NutriFitCore

/// Sheet with the combinable recipe filters. Nutrition limits are per serving.
struct RecipeFilterView: View {
    @Binding var filter: RecipeFilter
    @Environment(\.dismiss) private var dismiss

    @State private var mealType: MealType?
    @State private var prepMethod: PrepMethod?
    @State private var maxCalories: String
    @State private var minProtein: String
    @State private var maxCarbohydrates: String
    @State private var maxFat: String
    @State private var maxMinutes: String
    @State private var error: NutriFitError?

    init(filter: Binding<RecipeFilter>) {
        _filter = filter
        let current = filter.wrappedValue
        _mealType = State(initialValue: current.mealType)
        _prepMethod = State(initialValue: current.prepMethod)
        _maxCalories = State(initialValue: NumberInput.text(current.maxCaloriesPerServing))
        _minProtein = State(initialValue: NumberInput.text(current.minProteinPerServing))
        _maxCarbohydrates = State(initialValue: NumberInput.text(current.maxCarbohydratesPerServing))
        _maxFat = State(initialValue: NumberInput.text(current.maxFatPerServing))
        _maxMinutes = State(initialValue: NumberInput.text(current.maxPrepMinutes))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Meal Type", selection: $mealType) {
                        Text("Any").tag(MealType?.none)
                        ForEach(MealType.allCases) { type in
                            Text(type.displayName).tag(MealType?.some(type))
                        }
                    }
                    Picker("Method", selection: $prepMethod) {
                        Text("Any").tag(PrepMethod?.none)
                        ForEach(PrepMethod.allCases) { method in
                            Text(method.displayName).tag(PrepMethod?.some(method))
                        }
                    }
                    InputRow(title: "Max Preparation Time", unit: "min", text: $maxMinutes, keyboard: .numberPad)
                }
                Section {
                    InputRow(title: "Max Calories", unit: "kcal", text: $maxCalories)
                    InputRow(title: "Min Protein", unit: "g", text: $minProtein)
                    InputRow(title: "Max Carbohydrates", unit: "g", text: $maxCarbohydrates)
                    InputRow(title: "Max Fat", unit: "g", text: $maxFat)
                } header: {
                    Text("Per Serving")
                } footer: {
                    Text("Recipes without nutrition data or preparation time are hidden while a filter on that value is set.")
                }
                Section {
                    Button("Clear All Filters", role: .destructive) {
                        mealType = nil
                        prepMethod = nil
                        maxCalories = ""
                        minProtein = ""
                        maxCarbohydrates = ""
                        maxFat = ""
                        maxMinutes = ""
                    }
                }
            }
            .navigationTitle("Filters")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Apply", action: apply)
                        .accessibilityIdentifier("applyFiltersButton")
                }
            }
            .errorAlert($error)
        }
    }

    private func apply() {
        do {
            var updated = filter
            updated.mealType = mealType
            updated.prepMethod = prepMethod
            updated.maxCaloriesPerServing = try NumberInput.decimal(maxCalories, field: "Max calories")
            updated.minProteinPerServing = try NumberInput.decimal(minProtein, field: "Min protein")
            updated.maxCarbohydratesPerServing = try NumberInput.decimal(maxCarbohydrates, field: "Max carbohydrates")
            updated.maxFatPerServing = try NumberInput.decimal(maxFat, field: "Max fat")
            updated.maxPrepMinutes = try NumberInput.integer(maxMinutes, field: "Max preparation time")
            filter = updated
            dismiss()
        } catch {
            self.error = NutriFitError(error, operation: "apply the filters")
        }
    }
}
