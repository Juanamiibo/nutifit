import SwiftUI
import SwiftData
import NutriFitCore
import NutriFitData

/// Amount, unit and meal for a diary entry, with a live nutrition preview.
/// Used both to add a new entry and to change an existing one.
struct AmountView: View {
    private enum Mode {
        case add(LogTarget, day: DayKey, onDone: () -> Void)
        case edit(DiaryEntry)
    }

    private let mode: Mode
    private let name: String
    private let source: DiaryItemSource?
    private let profileID: UUID

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var quantityText: String
    @State private var unit: String
    @State private var mealType: MealType
    @State private var error: NutriFitError?
    @State private var isConfirmingDeletion = false

    /// Add `target` to the diary.
    init(target: LogTarget, profileID: UUID, day: DayKey, mealType: MealType, quantity: Double? = nil, onDone: @escaping () -> Void) {
        mode = .add(target, day: day, onDone: onDone)
        name = target.name
        source = target.source
        self.profileID = profileID
        let unit = DiaryLogging.units(for: target.source).first ?? DiaryUnit.grams
        _unit = State(initialValue: unit)
        _quantityText = State(initialValue: NumberInput.text(quantity ?? DiaryLogging.defaultQuantity(for: unit)))
        _mealType = State(initialValue: mealType)
    }

    /// Change an existing entry.
    init(editing entry: DiaryEntry, profileID: UUID) {
        mode = .edit(entry)
        name = entry.name
        source = entry.source
        self.profileID = profileID
        _unit = State(initialValue: entry.unit ?? DiaryUnit.serving)
        _quantityText = State(initialValue: NumberInput.text(entry.quantity ?? 1))
        _mealType = State(initialValue: entry.mealType)
    }

    var body: some View {
        switch mode {
        case .add:
            form
        case .edit:
            NavigationStack {
                form
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Cancel") { dismiss() }
                        }
                    }
            }
        }
    }

    private var form: some View {
        Form {
            Section {
                Text(name).font(.headline)
                if source == nil {
                    Text("This entry was saved without an amount and cannot be recalculated.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }

            if let source {
                Section("Amount") {
                    let units = DiaryLogging.units(for: source)
                    if units.count > 1 {
                        Picker("Unit", selection: $unit) {
                            ForEach(units, id: \.self) { unit in
                                Text(DiaryUnit.displayName(unit)).tag(unit)
                            }
                        }
                        .pickerStyle(.segmented)
                    }
                    InputRow(title: "Quantity", unit: DiaryUnit.displayName(unit, quantity: quantity ?? 2), text: $quantityText, identifier: "quantityField")
                    HStack {
                        ForEach(quickValues, id: \.self) { value in
                            Button(NumberInput.text(value)) {
                                quantityText = NumberInput.text(value)
                            }
                            .buttonStyle(.bordered)
                            .accessibilityIdentifier("quick-\(NumberInput.text(value))")
                        }
                    }
                }

                Section("Nutrition") {
                    preview(source)
                }
            }

            Section {
                Picker("Meal", selection: $mealType) {
                    ForEach(MealType.allCases) { meal in
                        Text(meal.displayName).tag(meal)
                    }
                }
            }

            if case .edit = mode {
                Section {
                    Button("Delete Entry", role: .destructive) {
                        isConfirmingDeletion = true
                    }
                }
            }
        }
        .navigationTitle(isAdding ? "Add to Diary" : "Edit Entry")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(isAdding ? "Add" : "Save", action: save)
                    .accessibilityIdentifier("saveEntryButton")
            }
        }
        .confirmationDialog("Delete Entry?", isPresented: $isConfirmingDeletion, titleVisibility: .visible) {
            Button("Delete", role: .destructive, action: delete)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("“\(name)” will be removed from this day.")
        }
        .errorAlert($error)
    }

    @ViewBuilder
    private func preview(_ source: DiaryItemSource) -> some View {
        if let quantity, let result = try? DiaryLogging.calculate(source, quantity: quantity, unit: unit) {
            LabeledContent("Calories", value: NutritionFormat.kcal(result.nutrients.energyKcal))
            LabeledContent("Protein", value: NutritionFormat.grams(result.nutrients.protein))
            LabeledContent("Carbohydrates", value: NutritionFormat.grams(result.nutrients.carbohydrates))
            LabeledContent("Fat", value: NutritionFormat.grams(result.nutrients.fat))
            if result.status != .complete {
                Text(result.status.explanation)
                    .font(.caption)
                    .foregroundStyle(result.status == .partial ? Color.orange : Color.secondary)
            }
        } else {
            Text("Enter an amount greater than 0.")
                .foregroundStyle(.secondary)
        }
    }

    private var isAdding: Bool {
        if case .add = mode { return true }
        return false
    }

    private var quantity: Double? {
        (try? NumberInput.decimal(quantityText, field: "Quantity")) ?? nil
    }

    private var quickValues: [Double] {
        switch unit {
        case DiaryUnit.grams, DiaryUnit.milliliters: [50, 100, 150, 200]
        case DiaryUnit.serving: [0.5, 1, 1.5, 2]
        default: [1, 2, 3]
        }
    }

    private func save() {
        let diary = DiaryStore(context: context, profileID: profileID)
        do {
            switch mode {
            case .add(let target, let day, let onDone):
                guard let quantity = try NumberInput.decimal(quantityText, field: "Quantity") else {
                    throw NutriFitError.invalidInput(field: "Quantity", reason: "Enter an amount.")
                }
                try diary.log(target.source, name: target.name, quantity: quantity, unit: unit, mealType: mealType, on: day)
                onDone()
            case .edit(let entry):
                if source != nil {
                    guard let quantity = try NumberInput.decimal(quantityText, field: "Quantity") else {
                        throw NutriFitError.invalidInput(field: "Quantity", reason: "Enter an amount.")
                    }
                    try diary.changeAmount(entry, quantity: quantity, unit: unit, mealType: mealType)
                } else {
                    try diary.update(entry, name: entry.name, mealType: mealType, nutrients: entry.nutrients)
                }
                dismiss()
            }
        } catch {
            self.error = NutriFitError(error, operation: "save the entry")
        }
    }

    private func delete() {
        guard case .edit(let entry) = mode else { return }
        do {
            dismiss()
            try DiaryStore(context: context, profileID: profileID).delete(entry)
        } catch {
            self.error = NutriFitError(error, operation: "delete the entry")
        }
    }
}
