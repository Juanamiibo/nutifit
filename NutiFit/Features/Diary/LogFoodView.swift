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

/// Amount + unit with a live nutrition preview. Grams/millilitres or servings
/// (0.5, 1, 2…), plus typical pieces when the food defines them.
struct AmountInput: View {
    let item: LoggedItem
    @Binding var quantity: Double?
    @Binding var unit: MeasurementUnit

    private var units: [MeasurementUnit] { availableUnits(for: item) }

    var body: some View {
        let result = quantity.map { NutritionEngine.portion(of: item, quantity: $0, unit: unit) }
        Group {
            DecimalField(title: "Amount", value: $quantity, unit: units.count == 1 ? unit.symbol : nil)
            if units.count > 1 {
                Picker("Unit", selection: $unit) {
                    ForEach(units) { unit in Text(label(for: unit)).tag(unit) }
                }
            }
            if unit == .serving {
                HStack {
                    ForEach([0.5, 1, 1.5, 2], id: \.self) { value in
                        Chip(title: Formatting.quantity(value), isSelected: quantity == value) { quantity = value }
                    }
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    MacroLine(macros: result?.macros)
                    Spacer()
                    if let result, result.macros != nil { NutritionStatusBadge(status: result.status) }
                }
                if let issue = result?.issue {
                    Label(issue.message, systemImage: "exclamationmark.circle").font(.caption).foregroundStyle(.red)
                }
                if let incomplete = result?.incompleteComponents, !incomplete.isEmpty {
                    Text("Not included: \(incomplete.joined(separator: ", "))").font(.caption).foregroundStyle(.orange)
                }
            }
        }
        .onAppear {
            if !units.contains(unit), let first = units.first { unit = first }
        }
    }

    private func label(for unit: MeasurementUnit) -> String {
        if case .food(let food) = item {
            if let portion = food.portion(for: unit) {
                return "\(unit.displayName) (\(portion.label) ≈ \(Formatting.quantity(portion.amount)) \(food.basis.baseUnit.symbol))"
            }
            if unit == .serving, let size = food.servingSize {
                return "Servings (\(Formatting.quantity(size)) \(food.basis.baseUnit.symbol))"
            }
        }
        return unit.displayName
    }
}

struct SelectedLogItem: Identifiable, Hashable {
    let id = UUID()
    let item: LoggedItem
    let defaultUnit: MeasurementUnit
}

/// "Log Food": foods, recipes, custom meals or quick values into a meal.
struct LogFoodView: View {
    enum Source: String, CaseIterable, Identifiable {
        case foods = "Foods", recipes = "Recipes", meals = "My Meals", quick = "Quick Add"
        var id: String { rawValue }
    }

    let profile: Profile
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(AppServices.self) private var services
    @Environment(ErrorCenter.self) private var errors
    @Query(sort: \Recipe.title) private var recipes: [Recipe]
    @Query private var customMeals: [CustomMeal]
    @State private var meal: MealType
    @State private var date: Date
    @State private var source: Source = .foods
    @State private var query = ""
    @State private var onlineResults: [FoodItem] = []
    @State private var isSearchingOnline = false
    @State private var selected: SelectedLogItem?
    @State private var showingCustomFood = false
    // Quick add
    @State private var quickName = ""
    @State private var quickEnergy: Double?
    @State private var quickProtein: Double?
    @State private var quickCarbs: Double?
    @State private var quickFat: Double?

    init(profile: Profile, meal: MealType, date: Date) {
        self.profile = profile
        _meal = State(initialValue: meal)
        _date = State(initialValue: date)
        let profileID = profile.id
        _customMeals = Query(filter: #Predicate<CustomMeal> { $0.profileID == profileID }, sort: \CustomMeal.name)
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Picker("Meal", selection: $meal) {
                        ForEach(MealType.allCases) { Label($0.label, systemImage: $0.systemImage).tag($0) }
                    }
                    DatePicker("Date & time", selection: $date)
                    Picker("Source", selection: $source) {
                        ForEach(Source.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }
                switch source {
                case .foods: foodsContent
                case .recipes: recipesContent
                case .meals: mealsContent
                case .quick: quickAddContent
                }
            }
            .navigationTitle("Log Food")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
            .navigationDestination(item: $selected) { selection in
                AmountStepView(selection: selection, meal: $meal, date: $date) { quantity, unit in
                    log(selection.item, quantity: quantity, unit: unit)
                }
            }
            .sheet(isPresented: $showingCustomFood) {
                CustomFoodEditor(initialName: query) { food in
                    selected = SelectedLogItem(item: .food(food), defaultUnit: food.basis.baseUnit)
                }
            }
            .errorAlert(errors)
        }
    }

    // MARK: Sources

    @ViewBuilder
    private var foodsContent: some View {
        let local = services.foodSearch.localSearch(query, context: context)
        Section {
            TextField("Search foods", text: $query)
                .textInputAutocapitalization(.never)
                .onChange(of: query) { _, _ in onlineResults = [] }
            if case .ambiguous(let matches) = local.resolution {
                Text("\(matches.count) foods match. Choose the right one (raw or cooked).").font(.caption).foregroundStyle(.orange)
            }
        }
        Section("Catalog") {
            ForEach(local.catalog.prefix(query.isEmpty ? 15 : 40), id: \.food.id) { match in foodButton(match.food) }
        }
        if !local.custom.isEmpty {
            Section("My Foods") { ForEach(local.custom) { foodButton($0) } }
        }
        if !local.cached.isEmpty {
            Section("Saved from Open Food Facts") { ForEach(local.cached) { foodButton($0) } }
        }
        Section {
            ForEach(onlineResults) { foodButton($0) }
            Button {
                Task { await searchOnline() }
            } label: {
                HStack {
                    Label("Search Open Food Facts", systemImage: "globe")
                    if isSearchingOnline { Spacer(); ProgressView() }
                }
            }
            .disabled(query.trimmingCharacters(in: .whitespaces).isEmpty || !services.connectivity.isOnline || isSearchingOnline)
            Button { showingCustomFood = true } label: { Label("Create Custom Food", systemImage: "plus.square.on.square") }
        } footer: {
            if !services.connectivity.isOnline { Text("Offline: the catalog and saved foods still work.") }
        }
    }

    @ViewBuilder
    private var recipesContent: some View {
        let tokens = TextNormalizer.normalize(query).split(separator: " ").map(String.init)
        let matching = recipes.filter { recipe in tokens.allSatisfy { recipe.searchText.contains($0) } }
        Section {
            TextField("Search recipes", text: $query)
        }
        Section {
            if matching.isEmpty {
                Text(recipes.isEmpty ? "Your recipe library is empty." : "No matching recipes.").foregroundStyle(.secondary)
            }
            ForEach(matching) { recipe in
                Button {
                    selected = SelectedLogItem(item: .recipe(RecipeSnapshot(recipeID: recipe.id, content: recipe.content)), defaultUnit: .serving)
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(recipe.title).foregroundStyle(.primary)
                        HStack {
                            MacroLine(macros: recipe.perServing, compact: true)
                            Spacer()
                            NutritionStatusBadge(status: recipe.status, isManual: recipe.isManualNutrition)
                        }
                    }
                }
            }
        } footer: {
            Text("Values per serving.")
        }
    }

    @ViewBuilder
    private var mealsContent: some View {
        Section {
            if customMeals.isEmpty {
                Text("No custom meals yet. Create them in Diary → My Meals, or save a logged meal from the day view.")
                    .foregroundStyle(.secondary)
            }
            ForEach(customMeals) { customMeal in
                Button {
                    selected = SelectedLogItem(item: customMeal.loggedItem, defaultUnit: .serving)
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(customMeal.name).foregroundStyle(.primary)
                        MacroLine(macros: NutritionEngine.mealTotal(customMeal.components).macros, compact: true)
                    }
                }
            }
        } footer: {
            Text("One serving is the whole meal as saved.")
        }
    }

    @ViewBuilder
    private var quickAddContent: some View {
        Section {
            TextField("Name (optional)", text: $quickName)
            MacroInputFields(energy: $quickEnergy, protein: $quickProtein, carbohydrates: $quickCarbs, fat: $quickFat)
        } header: {
            Text("Values you ate")
        } footer: {
            Text("Enter all four values (use 0 if it has none).")
        }
        Section {
            Button("Add to \(meal.label)") {
                guard let quickEnergy, let quickProtein, let quickCarbs, let quickFat else { return }
                let macros = Macros(energyKcal: quickEnergy, protein: quickProtein, carbohydrates: quickCarbs, fat: quickFat)
                guard macros.isValid else {
                    errors.report(AppError.validation("Values must be zero or greater."))
                    return
                }
                log(.quickAdd(macros), name: quickName.isEmpty ? "Quick add" : quickName, quantity: 1, unit: .serving)
            }
            .disabled(quickEnergy == nil || quickProtein == nil || quickCarbs == nil || quickFat == nil)
        }
    }

    private func foodButton(_ food: FoodItem) -> some View {
        Button {
            selected = SelectedLogItem(item: .food(food), defaultUnit: food.basis.baseUnit)
        } label: {
            FoodSummaryRow(food: food)
        }
        .buttonStyle(.plain)
    }

    private func searchOnline() async {
        isSearchingOnline = true
        defer { isSearchingOnline = false }
        do {
            onlineResults = try await services.foodSearch.onlineSearch(query, context: context)
        } catch {
            errors.report(error, context: "Open Food Facts")
        }
    }

    private func log(_ item: LoggedItem, name: String? = nil, quantity: Double, unit: MeasurementUnit) {
        let ok = errors.attempt("Log food") {
            _ = try DiaryRepository(context: context).log(item, name: name, quantity: quantity, unit: unit, meal: meal, at: date, profileID: profile.id)
        }
        if ok {
            services.refreshNotifications(profile: profile, context: context)
            dismiss()
        }
    }
}

/// Second step of logging: the amount.
struct AmountStepView: View {
    let selection: SelectedLogItem
    @Binding var meal: MealType
    @Binding var date: Date
    var onAdd: (Double, MeasurementUnit) -> Void
    @State private var quantity: Double?
    @State private var unit: MeasurementUnit

    init(selection: SelectedLogItem, meal: Binding<MealType>, date: Binding<Date>, onAdd: @escaping (Double, MeasurementUnit) -> Void) {
        self.selection = selection
        _meal = meal
        _date = date
        self.onAdd = onAdd
        _unit = State(initialValue: selection.defaultUnit)
        _quantity = State(initialValue: selection.defaultUnit == .serving ? 1 : nil)
    }

    var body: some View {
        Form {
            Section {
                Text(selection.item.displayName).font(.headline)
                if case .food(let food) = selection.item {
                    FoodSummaryRow(food: food)
                }
            }
            Section("Amount") {
                AmountInput(item: selection.item, quantity: $quantity, unit: $unit)
            }
            Section {
                Picker("Meal", selection: $meal) {
                    ForEach(MealType.allCases) { Text($0.label).tag($0) }
                }
                DatePicker("Date & time", selection: $date)
            }
        }
        .navigationTitle("Amount")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Add") {
                    if let quantity { onAdd(quantity, unit) }
                }
                .disabled(!canAdd)
            }
        }
    }

    private var canAdd: Bool {
        guard let quantity, quantity > 0 else { return false }
        return NutritionEngine.portion(of: selection.item, quantity: quantity, unit: unit).macros != nil
    }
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
