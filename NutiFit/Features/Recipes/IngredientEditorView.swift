import SwiftUI
import SwiftData

/// Edits one ingredient: amount, unit, linked food (or manual values), exclusion.
/// Shows the live calculation and asks for the missing data (density, piece weight)
/// instead of guessing.
struct IngredientEditorView: View {
    private enum ValueSource: Hashable { case food, manual }

    let isNew: Bool
    var onSave: (RecipeIngredient) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var ingredient: RecipeIngredient
    @State private var valueSource: ValueSource
    @State private var showingPicker = false

    init(ingredient: RecipeIngredient, isNew: Bool, onSave: @escaping (RecipeIngredient) -> Void) {
        self.isNew = isNew
        self.onSave = onSave
        _ingredient = State(initialValue: ingredient)
        _valueSource = State(initialValue: ingredient.manualMacros != nil ? .manual : .food)
    }

    private var evaluation: IngredientEvaluation { NutritionEngine.evaluate(ingredient) }

    var body: some View {
        NavigationStack {
            Form {
                if !ingredient.originalText.isEmpty && ingredient.originalText != ingredient.name {
                    Section("From the source") {
                        Text(ingredient.originalText).foregroundStyle(.secondary)
                    }
                }

                Section("Ingredient") {
                    TextField("Name", text: $ingredient.name)
                    DecimalField(title: "Amount", value: $ingredient.quantity, unit: nil)
                    Picker("Unit", selection: $ingredient.unit) {
                        Text("None").tag(MeasurementUnit?.none)
                        ForEach(MeasurementUnit.pickerOrder.filter { $0 != .serving || ingredient.unit == .serving }) { unit in
                            Text(unit.displayName).tag(MeasurementUnit?.some(unit))
                        }
                    }
                    if let unrecognized = ingredient.unrecognizedUnit, ingredient.unit == nil {
                        Text("The source used “\(unrecognized)”. Choose an equivalent unit.")
                            .font(.caption).foregroundStyle(.orange)
                    }
                    TextField("Note (e.g. diced)", text: Binding(
                        get: { ingredient.note ?? "" },
                        set: { ingredient.note = $0.isEmpty ? nil : $0 }
                    ))
                }

                Section {
                    Toggle("Exclude from nutrition", isOn: $ingredient.isExcluded)
                    if !ingredient.isExcluded {
                        Picker("Values from", selection: $valueSource) {
                            Text("Food").tag(ValueSource.food)
                            Text("Manual").tag(ValueSource.manual)
                        }
                        .pickerStyle(.segmented)
                        .onChange(of: valueSource) { _, source in
                            if source == .food {
                                ingredient.manualMacros = nil
                            } else if ingredient.manualMacros == nil {
                                ingredient.manualMacros = Macros()
                            }
                        }

                        if valueSource == .food {
                            foodSection
                        } else {
                            Text("Values for the whole amount of this ingredient.")
                                .font(.caption).foregroundStyle(.secondary)
                            MacroInputFields(
                                energy: manualBinding(\.energyKcal),
                                protein: manualBinding(\.protein),
                                carbohydrates: manualBinding(\.carbohydrates),
                                fat: manualBinding(\.fat)
                            )
                        }
                    }
                } header: {
                    Text("Nutrition")
                } footer: {
                    Text(ingredient.isExcluded
                         ? "Only exclude ingredients that add no meaningful energy (salt, water, spices to taste)."
                         : "NutiFit never invents values: leave it pending or enter what you know.")
                }

                Section("Result") {
                    HStack {
                        NutritionStatusBadge(status: evaluation.status)
                        Spacer()
                        if let amount = evaluation.basisAmount, let food = ingredient.food {
                            Text("= \(Formatting.quantity(NutritionRounding.round(amount, decimals: 1))) \(food.basis.baseUnit.symbol)")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                    MacroLine(macros: evaluation.macros)
                    if let note = evaluation.approximation {
                        Label(note, systemImage: NutritionStatus.estimated.systemImage).font(.caption).foregroundStyle(.orange)
                    }
                    if let issue = evaluation.issue {
                        Label(issue.message, systemImage: "exclamationmark.circle").font(.caption).foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle(isNew ? "Add Ingredient" : "Ingredient")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        if valueSource == .food { ingredient.manualMacros = nil }
                        if ingredient.originalText.isEmpty { ingredient.originalText = ingredient.name }
                        onSave(ingredient)
                        dismiss()
                    }
                    .disabled(ingredient.name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .sheet(isPresented: $showingPicker) {
                FoodPickerView(initialQuery: ingredient.name) { food in
                    ingredient.food = food
                    ingredient.manualMacros = nil
                }
            }
        }
    }

    @ViewBuilder
    private var foodSection: some View {
        if let food = ingredient.food {
            FoodSummaryRow(food: food)
            Button("Change Food…") { showingPicker = true }
            Button("Remove Food", role: .destructive) { ingredient.food = nil }

            if evaluation.issue == .needsDensity {
                DecimalField(title: "Density", value: densityBinding, unit: "g/ml", prompt: "e.g. 1.03")
                Text("Needed to convert between volume and weight for this food. Use a value from the packaging or a reliable source, or enter the amount in \(food.basis.baseUnit.symbol).")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if case .needsPortionWeight(let unit) = evaluation.issue {
                DecimalField(title: "Weight of 1 \(unit.symbol)", value: portionBinding(unit), unit: food.basis.baseUnit.symbol)
                Text("Weigh one \(unit.symbol) or check the packaging. It will be marked as estimated.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        } else {
            Button {
                showingPicker = true
            } label: {
                Label("Choose Food…", systemImage: "magnifyingglass")
            }
            switch FoodCatalog.bundled.resolve(ingredient.name) {
            case .ambiguous(let matches):
                Text("\(matches.count) foods match “\(ingredient.name)”. Choose the right one (check raw or cooked).")
                    .font(.caption).foregroundStyle(.orange)
            case .notFound:
                Text("Not in the catalog. Search Open Food Facts, create a custom food, or enter values manually.")
                    .font(.caption).foregroundStyle(.secondary)
            case .unique:
                EmptyView()
            }
        }
    }

    private var densityBinding: Binding<Double?> {
        Binding(
            get: { ingredient.food?.densityGramsPerMl },
            set: { value in
                guard var food = ingredient.food else { return }
                food.densityGramsPerMl = (value ?? 0) > 0 ? value : nil
                ingredient.food = food
            }
        )
    }

    private func portionBinding(_ unit: MeasurementUnit) -> Binding<Double?> {
        Binding(
            get: { ingredient.food?.portion(for: unit)?.amount },
            set: { value in
                guard var food = ingredient.food else { return }
                food.portions.removeAll { $0.unit == unit }
                if let value, value > 0 {
                    food.portions.append(FoodPortion(unit: unit, label: "1 \(unit.symbol), entered by you", amount: value))
                }
                ingredient.food = food
            }
        )
    }

    private func manualBinding(_ keyPath: WritableKeyPath<Macros, Double>) -> Binding<Double?> {
        Binding(
            get: { ingredient.manualMacros?[keyPath: keyPath] },
            set: { value in
                var macros = ingredient.manualMacros ?? Macros()
                macros[keyPath: keyPath] = max(0, value ?? 0)
                ingredient.manualMacros = macros
            }
        )
    }
}

struct FoodSummaryRow: View {
    let food: FoodItem

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(food.displayName).font(.body.weight(.medium))
                if food.state != .notApplicable {
                    Text(food.state.label)
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Color(.tertiarySystemFill), in: Capsule())
                }
            }
            Text("\(food.basis.label): \(Nutrient.energy.format(food.per100.energyKcal)) · P \(Nutrient.protein.format(food.per100.protein)) · C \(Nutrient.carbohydrates.format(food.per100.carbohydrates)) · F \(Nutrient.fat.format(food.per100.fat))")
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(food.source.displayName + (food.source.detail.map { " — \($0)" } ?? ""))
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .lineLimit(2)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Searches the offline catalog, custom foods, cached and live Open Food Facts.
struct FoodPickerView: View {
    let initialQuery: String
    var onSelect: (FoodItem) -> Void
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(AppServices.self) private var services
    @Environment(ErrorCenter.self) private var errors
    @State private var query: String
    @State private var onlineResults: [FoodItem] = []
    @State private var isSearchingOnline = false
    @State private var showingCustomFood = false

    init(initialQuery: String, onSelect: @escaping (FoodItem) -> Void) {
        self.initialQuery = initialQuery
        self.onSelect = onSelect
        _query = State(initialValue: initialQuery.split(separator: ",").first.map(String.init) ?? initialQuery)
    }

    var body: some View {
        let local = services.foodSearch.localSearch(query, context: context)
        NavigationStack {
            List {
                if case .ambiguous(let matches) = local.resolution {
                    Section {
                        Label("\(matches.count) foods match “\(query)”. Choose the right one — check whether it’s raw or cooked.", systemImage: "hand.point.up.left")
                            .font(.footnote)
                    }
                }
                if !local.catalog.isEmpty {
                    Section("NutiFit Catalog (offline)") {
                        ForEach(local.catalog.prefix(40), id: \.food.id) { match in
                            pickRow(match.food)
                        }
                    }
                }
                if !local.custom.isEmpty {
                    Section("My Foods") {
                        ForEach(local.custom) { pickRow($0) }
                    }
                }
                if !local.cached.isEmpty {
                    Section("Saved from Open Food Facts") {
                        ForEach(local.cached) { pickRow($0) }
                    }
                }
                Section {
                    ForEach(onlineResults) { pickRow($0) }
                    Button {
                        Task { await searchOnline() }
                    } label: {
                        HStack {
                            Label("Search Open Food Facts", systemImage: "globe")
                            if isSearchingOnline { Spacer(); ProgressView() }
                        }
                    }
                    .disabled(query.trimmingCharacters(in: .whitespaces).isEmpty || isSearchingOnline || !services.connectivity.isOnline)
                } header: {
                    Text("Open Food Facts")
                } footer: {
                    Text(services.connectivity.isOnline
                         ? "Packaged products from the community database. Only products with all four values are shown."
                         : "You’re offline. The local catalog and saved foods still work.")
                }
                Section {
                    Button {
                        showingCustomFood = true
                    } label: {
                        Label("Create Custom Food", systemImage: "plus.square.on.square")
                    }
                }
            }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search foods")
            .onChange(of: query) { _, _ in onlineResults = [] }
            .navigationTitle("Choose Food")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
            .sheet(isPresented: $showingCustomFood) {
                CustomFoodEditor(initialName: query) { food in
                    onSelect(food)
                    dismiss()
                }
            }
            .errorAlert(errors)
        }
    }

    private func pickRow(_ food: FoodItem) -> some View {
        Button {
            onSelect(food)
            dismiss()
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
            if onlineResults.isEmpty {
                errors.report(AppError.network("No complete products found on Open Food Facts for “\(query)”."))
            }
        } catch {
            errors.report(error, context: "Open Food Facts")
        }
    }
}

/// A food with values typed by the user (per 100 g or 100 ml).
struct CustomFoodEditor: View {
    var onSave: (FoodItem) -> Void
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(AppServices.self) private var services
    @Environment(ErrorCenter.self) private var errors
    @State private var name: String
    @State private var brand = ""
    @State private var state: FoodState = .notApplicable
    @State private var basis: NutritionBasis = .per100g
    @State private var energy: Double?
    @State private var protein: Double?
    @State private var carbohydrates: Double?
    @State private var fat: Double?
    @State private var density: Double?
    @State private var servingSize: Double?

    init(initialName: String, onSave: @escaping (FoodItem) -> Void) {
        self.onSave = onSave
        _name = State(initialValue: initialName)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Food") {
                    TextField("Name", text: $name)
                    TextField("Brand (optional)", text: $brand)
                    Picker("State", selection: $state) {
                        ForEach(FoodState.allCases, id: \.self) { Text($0.label).tag($0) }
                    }
                }
                Section {
                    Picker("Values are", selection: $basis) {
                        ForEach(NutritionBasis.allCases, id: \.self) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    MacroInputFields(energy: $energy, protein: $protein, carbohydrates: $carbohydrates, fat: $fat)
                } header: {
                    Text("Nutrition")
                } footer: {
                    Text("Copy the values from the packaging label. All four are required.")
                }
                Section {
                    DecimalField(title: "Serving size", value: $servingSize, unit: basis.baseUnit.symbol, prompt: "Optional")
                    DecimalField(title: "Density", value: $density, unit: "g/ml", prompt: "Optional")
                } footer: {
                    Text("Density is only needed to convert between millilitres and grams.")
                }
            }
            .navigationTitle("Custom Food")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || energy == nil || protein == nil || carbohydrates == nil || fat == nil)
                }
            }
            .errorAlert(errors)
        }
    }

    private func save() {
        guard let energy, let protein, let carbohydrates, let fat else { return }
        let food = FoodItem(
            id: "custom:\(UUID().uuidString)",
            name: name.trimmingCharacters(in: .whitespaces),
            brand: brand.isEmpty ? nil : brand,
            state: state,
            category: "Custom",
            basis: basis,
            per100: Macros(energyKcal: energy, protein: protein, carbohydrates: carbohydrates, fat: fat),
            densityGramsPerMl: (density ?? 0) > 0 ? density : nil,
            servingSize: (servingSize ?? 0) > 0 ? servingSize : nil,
            source: NutritionSource(kind: .userEntered, detail: "Created in NutiFit", retrievedAt: Date())
        )
        let saved = errors.attempt("Custom food") {
            try services.foodSearch.saveCustomFood(food, context: context)
        }
        if saved {
            onSave(food)
            dismiss()
        }
    }
}
