import SwiftUI
import SwiftData
import NutriFitCore
import NutriFitData

/// Goal, daily targets and food preferences of one profile. All values are the
/// user's own references: nothing is calculated or recommended.
struct GoalsEditorView: View {
    let profile: Profile

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var goal: GoalType
    @State private var kcal: String
    @State private var protein: String
    @State private var carbohydrates: String
    @State private var fat: String
    @State private var preferences: String
    @State private var dislikedFoods: String
    @State private var error: NutriFitError?

    init(profile: Profile) {
        self.profile = profile
        let targets = profile.targets
        _goal = State(initialValue: profile.goal)
        _kcal = State(initialValue: NumberInput.text(targets.energyKcal))
        _protein = State(initialValue: NumberInput.text(targets.protein))
        _carbohydrates = State(initialValue: NumberInput.text(targets.carbohydrates))
        _fat = State(initialValue: NumberInput.text(targets.fat))
        _preferences = State(initialValue: profile.preferences)
        _dislikedFoods = State(initialValue: profile.dislikedFoods)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Goal") {
                    Picker("Goal", selection: $goal) {
                        ForEach(GoalType.allCases) { goal in
                            Text(goal.displayName).tag(goal)
                        }
                    }
                    .pickerStyle(.segmented)
                }
                Section {
                    InputRow(title: "Calories", unit: "kcal", text: $kcal, keyboard: .numberPad, identifier: "targetKcal")
                    InputRow(title: "Protein", unit: "g", text: $protein, identifier: "targetProtein")
                    InputRow(title: "Carbohydrates", unit: "g", text: $carbohydrates, identifier: "targetCarbohydrates")
                    InputRow(title: "Fat", unit: "g", text: $fat, identifier: "targetFat")
                } header: {
                    Text("Daily Targets")
                } footer: {
                    Text("Enter your own reference values; leave a field empty to skip it. NutriFit does not estimate needs from body data and does not recommend targets.")
                }
                Section {
                    TextField("For example: vegetarian, high protein", text: $preferences, axis: .vertical)
                } header: {
                    Text("Food Preferences")
                }
                Section {
                    TextField("Comma-separated, for example: mushrooms, olives", text: $dislikedFoods, axis: .vertical)
                        .accessibilityIdentifier("dislikedFoodsField")
                } header: {
                    Text("Foods I Don't Like")
                } footer: {
                    Text("Recipes that contain them are marked in the library and never suggested.")
                }
            }
            .navigationTitle("Goals & Preferences")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .accessibilityIdentifier("saveGoalsButton")
                }
            }
            .errorAlert($error)
        }
    }

    private func save() {
        do {
            let targets = NutritionTargets(
                energyKcal: try NumberInput.decimal(kcal, field: "Calories"),
                protein: try NumberInput.decimal(protein, field: "Protein"),
                carbohydrates: try NumberInput.decimal(carbohydrates, field: "Carbohydrates"),
                fat: try NumberInput.decimal(fat, field: "Fat")
            )
            try ProfileStore(context: context).updateGoals(
                profile,
                goal: goal,
                targets: targets,
                preferences: preferences,
                dislikedFoods: dislikedFoods
            )
            dismiss()
        } catch {
            self.error = NutriFitError(error, operation: "save the goals")
        }
    }
}
