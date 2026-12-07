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
    /// One food per item: "lentejas" and "chorizo" are two items, never one phrase.
    @State private var disliked: [String]
    @State private var newDisliked = ""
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
        _disliked = State(initialValue: profile.dislikedList)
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
                    ForEach(disliked, id: \.self) { food in
                        Text(food)
                    }
                    .onDelete { disliked.remove(atOffsets: $0) }
                    HStack {
                        TextField("Add a food, for example lentejas", text: $newDisliked)
                            .onSubmit(addDisliked)
                            .submitLabel(.done)
                            .accessibilityIdentifier("newDislikedField")
                        Button("Add", action: addDisliked)
                            .disabled(newDisliked.trimmingCharacters(in: .whitespaces).isEmpty)
                            .accessibilityIdentifier("addDislikedButton")
                    }
                } header: {
                    Text("Foods I Don't Like")
                } footer: {
                    Text("One food per row; swipe to remove. Recipes that contain any of them are hidden in the library (you can show them) and never suggested.")
                }
                Section {
                    TextField("For example: vegetarian, high protein", text: $preferences, axis: .vertical)
                } header: {
                    Text("Food Preferences")
                } footer: {
                    Text("A note for yourself. It does not filter recipes.")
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

    /// Adds the typed food (a comma also separates several foods).
    private func addDisliked() {
        for item in FoodPreferences.items(newDisliked) where !disliked.contains(where: { Validation.comparisonKey($0) == Validation.comparisonKey(item) }) {
            disliked.append(item)
        }
        newDisliked = ""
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
                dislikedFoods: (disliked + FoodPreferences.items(newDisliked)).joined(separator: ", ")
            )
            dismiss()
        } catch {
            self.error = NutriFitError(error, operation: "save the goals")
        }
    }
}
