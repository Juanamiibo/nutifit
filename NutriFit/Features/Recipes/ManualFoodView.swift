import SwiftUI
import NutriFitCore

/// Nutrition values typed by the user, per 100 g or per 100 ml (from a label).
struct ManualFoodView: View {
    let onSave: (Food) -> Void

    @State private var name: String
    @State private var basis: FoodBasis = .per100g
    @State private var energyKcal = ""
    @State private var protein = ""
    @State private var carbohydrates = ""
    @State private var fat = ""
    @State private var pieceGrams = ""
    @State private var error: NutriFitError?

    init(ingredientName: String, onSave: @escaping (Food) -> Void) {
        self.onSave = onSave
        _name = State(initialValue: ingredientName)
    }

    var body: some View {
        Form {
            Section {
                TextField("Name", text: $name)
                Picker("Values Are", selection: $basis) {
                    ForEach(FoodBasis.allCases) { basis in
                        Text(basis.displayName).tag(basis)
                    }
                }
                .pickerStyle(.segmented)
            }
            Section {
                InputRow(title: "Calories", unit: "kcal", text: $energyKcal)
                InputRow(title: "Protein", unit: "g", text: $protein)
                InputRow(title: "Carbohydrates", unit: "g", text: $carbohydrates)
                InputRow(title: "Fat", unit: "g", text: $fat)
            } header: {
                Text(basis == .per100g ? "Per 100 g" : "Per 100 ml")
            }
            Section {
                InputRow(title: "Weight of One Piece", unit: "g", text: $pieceGrams)
            } footer: {
                Text("Optional. Needed only if the recipe counts pieces (for example “2 bars”).")
            }
        }
        .navigationTitle("Manual Values")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Use", action: save)
            }
        }
        .errorAlert($error)
    }

    private func save() {
        do {
            guard let kcal = try NumberInput.decimal(energyKcal, field: "Calories"),
                  let protein = try NumberInput.decimal(protein, field: "Protein"),
                  let carbohydrates = try NumberInput.decimal(carbohydrates, field: "Carbohydrates"),
                  let fat = try NumberInput.decimal(fat, field: "Fat") else {
                throw NutriFitError.invalidInput(field: "Nutrition", reason: "Enter calories, protein, carbohydrates and fat.")
            }
            let food = try Food.manual(
                name: name,
                basis: basis,
                per100: Nutrients(energyKcal: kcal, protein: protein, carbohydrates: carbohydrates, fat: fat),
                pieceGrams: try NumberInput.decimal(pieceGrams, field: "Weight of one piece")
            )
            onSave(food)
        } catch {
            self.error = NutriFitError(error, operation: "save the values")
        }
    }
}
