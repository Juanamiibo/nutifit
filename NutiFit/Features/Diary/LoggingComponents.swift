import SwiftUI
import SwiftData

/// Units that make sense for an item, in a sensible order.
func availableUnits(for item: LoggedItem) -> [MeasurementUnit] {
    switch item {
    case .food(let food):
        var units: [MeasurementUnit] = [food.basis.baseUnit]
        if NutritionEngine.effectiveDensity(of: food) != nil {
            units.append(food.basis == .per100g ? .milliliter : .gram)
        }
        if food.servingSize != nil { units.append(.serving) }
        for portion in food.portions where !units.contains(portion.unit) { units.append(portion.unit) }
        return units
    case .recipe(let snapshot):
        return snapshot.totalWeightGrams != nil ? [.serving, .gram] : [.serving]
    case .customMeal, .quickAdd:
        return [.serving]
    }
}

/// Amount + unit with a live nutrition preview. One amount field, the unit, and
/// quick values for the chosen unit (50/100/150/200 g, ½/1/1½/2 servings…).
struct AmountInput: View {
    let item: LoggedItem
    @Binding var quantity: Double?
    @Binding var unit: MeasurementUnit
    var autoFocus = false

    private var units: [MeasurementUnit] { availableUnits(for: item) }

    var body: some View {
        let result = quantity.map { NutritionEngine.portion(of: item, quantity: $0, unit: unit) }
        Group {
            DecimalField(title: "Amount", value: $quantity, unit: units.count == 1 ? shortLabel(for: unit) : nil, autoFocus: autoFocus)
            if units.count > 1 {
                Picker("Unit", selection: $unit) {
                    ForEach(units) { unit in Text(shortLabel(for: unit)).tag(unit) }
                }
                .pickerStyle(.segmented)
                .onChange(of: unit) { _, newUnit in
                    // A new unit makes the old number meaningless (150 g ≠ 150 servings).
                    quantity = newUnit.dimension == .count ? 1 : nil
                }
            }
            HStack(spacing: 8) {
                ForEach(quickValues, id: \.self) { value in
                    Chip(title: quickLabel(value), isSelected: quantity == value) { quantity = value }
                }
            }
            HStack(alignment: .firstTextBaseline) {
                if let macros = result?.macros {
                    MacroLine(macros: macros)
                } else {
                    Text(result?.issue?.message ?? "Enter an amount")
                        .font(.subheadline)
                        .foregroundStyle(result?.issue == nil ? Color.secondary : Color.red)
                }
                Spacer()
                if let result, result.macros != nil, result.status != .complete {
                    NutritionStatusBadge(status: result.status)
                }
            }
            if let incomplete = result?.incompleteComponents, !incomplete.isEmpty {
                Text("Not included: \(incomplete.joined(separator: ", "))").font(.caption).foregroundStyle(.orange)
            }
        }
        .onAppear {
            if !units.contains(unit), let first = units.first { unit = first }
        }
    }

    private var quickValues: [Double] {
        switch unit.dimension {
        case .mass: return [50, 100, 150, 200]
        case .volume: return [100, 200, 250, 330]
        case .count: return unit == .serving ? [0.5, 1, 1.5, 2] : [1, 2, 3]
        }
    }

    private func quickLabel(_ value: Double) -> String {
        switch unit.dimension {
        case .mass, .volume: return "\(Formatting.quantity(value)) \(unit.symbol)"
        case .count:
            switch value {
            case 0.5: return "½"
            case 1.5: return "1½"
            default: return Formatting.quantity(value)
            }
        }
    }

    /// Short labels for the unit control: "g", "ml", "servings", "pieces (50 g)".
    private func shortLabel(for unit: MeasurementUnit) -> String {
        if case .food(let food) = item, let portion = food.portion(for: unit) {
            return "\(unit.displayName.components(separatedBy: " ").first ?? unit.symbol) (\(Formatting.quantity(portion.amount)) \(food.basis.baseUnit.symbol))"
        }
        if case .food(let food) = item, unit == .serving, let size = food.servingSize {
            return "Servings (\(Formatting.quantity(size)) \(food.basis.baseUnit.symbol))"
        }
        switch unit {
        case .gram, .milliliter, .kilogram, .liter: return unit.symbol
        case .serving: return "Servings"
        default: return unit.displayName.components(separatedBy: " ").first ?? unit.symbol
        }
    }
}

struct SelectedLogItem: Identifiable, Hashable {
    let id = UUID()
    let item: LoggedItem
    let defaultUnit: MeasurementUnit
}

/// Change amount, meal or time of a logged entry, or delete it.
struct EditEntrySheet: View {
    let entry: DiaryEntry
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(ErrorCenter.self) private var errors
    @State private var quantity: Double?
    @State private var unit: MeasurementUnit
    @State private var meal: MealType
    @State private var date: Date
    @State private var confirmDelete = false

    init(entry: DiaryEntry) {
        self.entry = entry
        _quantity = State(initialValue: entry.quantity)
        _unit = State(initialValue: entry.unit)
        _meal = State(initialValue: entry.meal)
        _date = State(initialValue: entry.loggedAt)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(entry.name).font(.headline)
                    if let item = entry.item, !isQuickAdd(item) {
                        AmountInput(item: item, quantity: $quantity, unit: $unit)
                    } else {
                        MacroLine(macros: entry.macros)
                    }
                }
                Section {
                    Picker("Meal", selection: $meal) {
                        ForEach(MealType.allCases) { Text($0.label).tag($0) }
                    }
                    DatePicker("Date & time", selection: $date)
                }
                Section {
                    Button("Delete Entry", role: .destructive) { confirmDelete = true }
                }
            }
            .navigationTitle("Edit Entry")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        guard let quantity else { return }
                        let ok = errors.attempt("Edit entry") {
                            try DiaryRepository(context: context).update(entry, quantity: quantity, unit: unit, meal: meal, at: date)
                        }
                        if ok { dismiss() }
                    }
                    .disabled(quantity == nil)
                }
            }
            .confirmationDialog("Delete this entry?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete Entry", role: .destructive) {
                    // Dismiss first so no visible view reads the deleted model afterwards.
                    let entryToDelete = self.entry
                    dismiss()
                    Task { @MainActor in
                        errors.attempt("Delete entry") { try DiaryRepository(context: context).delete(entryToDelete) }
                    }
                }
            } message: {
                Text("“\(entry.name)” will be removed from your diary.")
            }
            .errorAlert(errors)
        }
    }

    private func isQuickAdd(_ item: LoggedItem) -> Bool {
        if case .quickAdd = item { return true }
        return false
    }
}

/// Log water with common amounts or a custom one.
struct WaterEntrySheet: View {
    let profile: Profile
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(ErrorCenter.self) private var errors
    @State private var amount: Double? = 250
    @State private var date: Date

    init(profile: Profile, date: Date) {
        self.profile = profile
        let now = Date()
        let calendar = Calendar.current
        // Logging for another day keeps the current time of day.
        let time = calendar.dateComponents([.hour, .minute], from: now)
        _date = State(initialValue: calendar.isDate(date, inSameDayAs: now)
                      ? now
                      : calendar.date(bySettingHour: time.hour ?? 12, minute: time.minute ?? 0, second: 0, of: date) ?? date)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Amount") {
                    FlowLayout(spacing: 8) {
                        ForEach([150.0, 200, 250, 330, 500, 750], id: \.self) { value in
                            Chip(title: "\(Int(value)) ml", isSelected: amount == value) { amount = value }
                        }
                    }
                    .padding(.vertical, 4)
                    DecimalField(title: "Custom", value: $amount, unit: "ml")
                }
                Section {
                    DatePicker("Date & time", selection: $date)
                }
            }
            .navigationTitle("Log Water")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        guard let amount else { return }
                        let ok = errors.attempt("Log water") {
                            _ = try DiaryRepository(context: context).addWater(amount, at: date, profileID: profile.id)
                        }
                        if ok { dismiss() }
                    }
                    .disabled((amount ?? 0) <= 0)
                }
            }
            .errorAlert(errors)
        }
        .presentationDetents([.medium])
    }
}
