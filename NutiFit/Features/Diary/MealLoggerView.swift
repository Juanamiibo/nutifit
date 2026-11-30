import SwiftUI
import SwiftData

/// Something chosen to be added to a meal, waiting for its amount.
struct PendingAdd: Identifiable {
    let id = UUID()
    var item: LoggedItem
    var name: String
    var quantity: Double?
    var unit: MeasurementUnit
}

/// Logging a whole meal in one place (docs/ITERACIONES.md, iteration 1):
/// search → amount → Add, as many times as needed, then Done.
/// Every item is saved to the diary as soon as it is added.
struct MealLoggerView: View {
    private enum OnlineSearch: Equatable {
        case idle, offline, searching
        case results([FoodItem])
        case failed(String)
    }

    let profile: Profile
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(AppServices.self) private var services
    @Environment(ErrorCenter.self) private var errors
    @Query(sort: \Recipe.title) private var recipes: [Recipe]
    @Query private var customMeals: [CustomMeal]
    @Query private var dayEntries: [DiaryEntry]
    @State private var meal: MealType
    @State private var date: Date
    @State private var query = ""
    @State private var online: OnlineSearch = .idle
    @State private var pending: PendingAdd?
    @State private var recent: [DiaryRepository.RecentItem] = []
    @State private var pendingDeletion: DiaryEntry?
    @State private var showingQuickAdd = false
    @State private var showingCustomFood = false
    @FocusState private var searchFocused: Bool

    init(profile: Profile, meal: MealType, date: Date) {
        self.profile = profile
        _meal = State(initialValue: meal)
        _date = State(initialValue: date)
        let profileID = profile.id
        let interval = NutritionAggregator.dayInterval(containing: date, calendar: .current)
        let start = interval.start, end = interval.end
        _dayEntries = Query(filter: #Predicate<DiaryEntry> { $0.profileID == profileID && $0.loggedAt >= start && $0.loggedAt < end },
                            sort: \DiaryEntry.loggedAt)
        _customMeals = Query(filter: #Predicate<CustomMeal> { $0.profileID == profileID }, sort: \CustomMeal.name)
    }

    private var mealEntries: [DiaryEntry] { dayEntries.filter { $0.meal == meal } }
    private var trimmedQuery: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            List {
                if trimmedQuery.isEmpty {
                    addedSection
                    recentSection
                    if !customMeals.isEmpty { myMealsSection(customMeals) }
                    Section {
                        Button { showingQuickAdd = true } label: { Label("Quick Add Calories & Macros", systemImage: "number") }
                    }
                } else {
                    searchResults
                }
            }
            .listStyle(.insetGrouped)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Add food, recipe or meal")
            .searchFocused($searchFocused)
            .autocorrectionDisabled()
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) { mealMenu }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }.fontWeight(.semibold)
                }
            }
            .task { recent = DiaryRepository(context: context).recentItems(profileID: profile.id) }
            .task(id: trimmedQuery) { await searchOnline(trimmedQuery) }
            .sheet(item: $pending) { pending in
                AmountSheet(pending: pending) { quantity, unit in
                    add(pending.item, name: pending.name, quantity: quantity, unit: unit)
                }
            }
            .sheet(isPresented: $showingQuickAdd) {
                QuickAddSheet { name, macros in
                    add(.quickAdd(macros), name: name, quantity: 1, unit: .serving)
                }
            }
            .sheet(isPresented: $showingCustomFood) {
                CustomFoodEditor(initialName: trimmedQuery) { food in
                    // Let the editor finish closing before opening the amount sheet.
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                        pending = PendingAdd(item: .food(food), name: food.displayName, quantity: nil, unit: food.basis.baseUnit)
                    }
                }
            }
            .confirmationDialog("Remove “\(pendingDeletion?.name ?? "")” from \(meal.label)?",
                                isPresented: Binding(get: { pendingDeletion != nil }, set: { if !$0 { pendingDeletion = nil } }),
                                titleVisibility: .visible) {
                Button("Remove", role: .destructive) {
                    if let entry = pendingDeletion {
                        errors.attempt("Remove entry") { try DiaryRepository(context: context).delete(entry) }
                        services.refreshNotifications(profile: profile, context: context)
                    }
                    pendingDeletion = nil
                }
            }
            .errorAlert(errors)
        }
    }

    // MARK: Title

    private var mealMenu: some View {
        Menu {
            Picker("Meal", selection: $meal) {
                ForEach(MealType.allCases) { Label($0.label, systemImage: $0.systemImage).tag($0) }
            }
        } label: {
            VStack(spacing: 0) {
                HStack(spacing: 4) {
                    Text(meal.label).font(.headline)
                    Image(systemName: "chevron.down").font(.caption.weight(.semibold))
                }
                if !Calendar.current.isDateInToday(date) {
                    Text(date, format: .dateTime.weekday(.abbreviated).day().month(.abbreviated))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .foregroundStyle(.primary)
        }
        .accessibilityLabel("Meal: \(meal.label). Change meal")
    }

    // MARK: Empty search: what's in this meal + recents

    private var addedSection: some View {
        let total = Macros.sum(mealEntries.map(\.macros))
        return Section {
            if mealEntries.isEmpty {
                Text("Nothing added yet. Search above, or tap ⊕ on a recent food.")
                    .foregroundStyle(.secondary)
            }
            ForEach(mealEntries) { entry in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(entry.name).lineLimit(1)
                        Text(entry.amountDescription).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(Nutrient.energy.format(entry.energyKcal))
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
                .swipeActions {
                    Button(role: .destructive) { pendingDeletion = entry } label: { Label("Remove", systemImage: "trash") }
                }
            }
        } header: {
            HStack {
                Text("In this \(meal.label.lowercased())")
                Spacer()
                if !mealEntries.isEmpty {
                    Text(Nutrient.energy.format(total.energyKcal)).monospacedDigit()
                }
            }
        } footer: {
            if !mealEntries.isEmpty {
                MacroLine(macros: total, compact: true)
            }
        }
    }

    @ViewBuilder
    private var recentSection: some View {
        if !recent.isEmpty {
            Section("Recent") {
                ForEach(recent) { item in
                    HStack {
                        Button {
                            pending = PendingAdd(item: item.item, name: item.name, quantity: item.quantity, unit: item.unit)
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.name).foregroundStyle(.primary).lineLimit(1)
                                Text("\(item.unit.format(item.quantity)) · \(Nutrient.energy.format(item.lastMacros.energyKcal))")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.borderless)
                        Button {
                            add(item.item, name: item.name, quantity: item.quantity, unit: item.unit)
                        } label: {
                            Image(systemName: "plus.circle.fill").font(.title2)
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("Add \(item.name), \(item.unit.format(item.quantity))")
                    }
                }
            }
        }
    }

    private func myMealsSection(_ meals: [CustomMeal]) -> some View {
        Section("My Meals") {
            ForEach(meals) { customMeal in
                resultButton(title: customMeal.name,
                             detail: NutritionEngine.mealTotal(customMeal.components).macros.map { "\(Nutrient.energy.format($0.energyKcal)) per meal" }) {
                    pending = PendingAdd(item: customMeal.loggedItem, name: customMeal.name, quantity: 1, unit: .serving)
                }
            }
        }
    }

    // MARK: Search results

    @ViewBuilder
    private var searchResults: some View {
        let local = services.foodSearch.localSearch(trimmedQuery, context: context)
        let tokens = TextNormalizer.normalize(trimmedQuery).split(separator: " ").map(String.init)
        let matchingRecipes = recipes.filter { recipe in tokens.allSatisfy { recipe.searchText.contains($0) } }.prefix(5)
        let matchingMeals = customMeals.filter { meal in tokens.allSatisfy { TextNormalizer.normalize(meal.name).contains($0) } }
        let localIDs = Set(local.catalog.map(\.food.id) + local.custom.map(\.id) + local.cached.map(\.id))
        let newOnlineFoods = onlineFoods.filter { !localIDs.contains($0.id) }

        if !matchingRecipes.isEmpty {
            Section("Recipes") {
                ForEach(Array(matchingRecipes)) { recipe in
                    resultButton(title: recipe.title,
                                 detail: recipe.perServing.map { "\(Nutrient.energy.format($0.energyKcal)) per serving" } ?? "No nutrition data") {
                        pending = PendingAdd(item: .recipe(RecipeSnapshot(recipeID: recipe.id, content: recipe.content)),
                                             name: recipe.title, quantity: 1, unit: .serving)
                    }
                }
            }
        }
        if !matchingMeals.isEmpty { myMealsSection(matchingMeals) }

        Section {
            if case .ambiguous = local.resolution {
                Text("Several foods match. Pick the right one — check raw or cooked.")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
            ForEach(local.catalog.prefix(20), id: \.food.id) { match in foodButton(match.food) }
            ForEach(local.custom) { foodButton($0) }
            ForEach(local.cached) { foodButton($0) }
            if local.catalog.isEmpty && local.custom.isEmpty && local.cached.isEmpty {
                Text("Not in your foods yet.").foregroundStyle(.secondary)
            }
        } header: {
            Text("Foods")
        }

        Section {
            switch online {
            case .idle:
                EmptyView()
            case .offline:
                Label("You’re offline. Online products appear when you reconnect.", systemImage: "wifi.slash")
                    .font(.footnote).foregroundStyle(.secondary)
            case .searching:
                HStack { ProgressView(); Text("Searching Open Food Facts…").foregroundStyle(.secondary) }
            case .results:
                if newOnlineFoods.isEmpty {
                    Text("No more products found online.").font(.footnote).foregroundStyle(.secondary)
                }
                ForEach(newOnlineFoods.prefix(15)) { foodButton($0) }
            case .failed(let message):
                VStack(alignment: .leading, spacing: 6) {
                    Label(message, systemImage: "exclamationmark.triangle").font(.footnote).foregroundStyle(.orange)
                    Button("Try Again") { Task { await searchOnline(trimmedQuery, immediately: true) } }
                        .font(.footnote)
                }
            }
        } header: {
            if trimmedQuery.count >= 3 { Text("Packaged products (Open Food Facts)") }
        }

        Section {
            Button { showingCustomFood = true } label: {
                Label("Create “\(trimmedQuery)” with its label values", systemImage: "plus.square.on.square")
            }
            Button { showingQuickAdd = true } label: { Label("Quick Add Calories & Macros", systemImage: "number") }
        }
    }

    private var onlineFoods: [FoodItem] {
        if case .results(let foods) = online { return foods }
        return []
    }

    private func foodButton(_ food: FoodItem) -> some View {
        resultButton(title: food.displayName, detail: foodDetail(food)) {
            pending = PendingAdd(item: .food(food), name: food.displayName, quantity: nil, unit: food.basis.baseUnit)
        }
    }

    private func foodDetail(_ food: FoodItem) -> String {
        var parts: [String] = []
        if food.state != .notApplicable { parts.append(food.state.label) }
        parts.append("\(Nutrient.energy.format(food.per100.energyKcal)) \(food.basis.label)")
        return parts.joined(separator: " · ")
    }

    private func resultButton(title: String, detail: String?, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).foregroundStyle(.primary).lineLimit(2)
                if let detail {
                    Text(detail).font(.caption).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: Actions

    private func add(_ item: LoggedItem, name: String, quantity: Double, unit: MeasurementUnit) {
        let wasSearching = !trimmedQuery.isEmpty
        let added = errors.attempt("Log food") {
            _ = try DiaryRepository(context: context).log(item, name: name, quantity: quantity, unit: unit, meal: meal,
                                                          at: loggingTime, profileID: profile.id)
        }
        guard added else { return }
        query = ""
        online = .idle
        recent = DiaryRepository(context: context).recentItems(profileID: profile.id)
        services.refreshNotifications(profile: profile, context: context)
        if wasSearching {
            // Ready for the next food straight away.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { searchFocused = true }
        }
    }

    /// Today: now. Another day: that day at the current time of day.
    private var loggingTime: Date {
        let calendar = Calendar.current
        let now = Date()
        if calendar.isDate(date, inSameDayAs: now) { return now }
        let time = calendar.dateComponents([.hour, .minute], from: now)
        return calendar.date(bySettingHour: time.hour ?? 12, minute: time.minute ?? 0, second: 0, of: date) ?? date
    }

    /// Searches Open Food Facts automatically while typing (debounced).
    private func searchOnline(_ text: String, immediately: Bool = false) async {
        guard text.count >= 3 else { online = .idle; return }
        guard services.connectivity.isOnline else { online = .offline; return }
        if !immediately {
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled else { return }
        }
        online = .searching
        do {
            let foods = try await services.foodSearch.onlineSearch(text, context: context)
            guard !Task.isCancelled, text == trimmedQuery else { return }
            online = .results(foods)
        } catch {
            guard !Task.isCancelled, text == trimmedQuery else { return }
            online = .failed("Couldn’t reach Open Food Facts: \(AppError.from(error).localizedDescription)")
        }
    }
}

/// The amount step: one field (already focused), the unit, quick values, live calories.
struct AmountSheet: View {
    let pending: PendingAdd
    var onAdd: (Double, MeasurementUnit) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var quantity: Double?
    @State private var unit: MeasurementUnit

    init(pending: PendingAdd, onAdd: @escaping (Double, MeasurementUnit) -> Void) {
        self.pending = pending
        self.onAdd = onAdd
        _quantity = State(initialValue: pending.quantity)
        _unit = State(initialValue: pending.unit)
    }

    private var canAdd: Bool {
        guard let quantity, quantity > 0 else { return false }
        return NutritionEngine.portion(of: pending.item, quantity: quantity, unit: unit).macros != nil
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    AmountInput(item: pending.item, quantity: $quantity, unit: $unit, autoFocus: true)
                } header: {
                    Text(pending.name).font(.headline).foregroundStyle(.primary).textCase(nil)
                }
            }
            .navigationTitle("Amount")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        guard let quantity else { return }
                        onAdd(quantity, unit)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .disabled(!canAdd)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

/// Calories and macros typed directly (e.g. from a restaurant menu).
struct QuickAddSheet: View {
    var onAdd: (String, Macros) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(ErrorCenter.self) private var errors
    @State private var name = ""
    @State private var energy: Double?
    @State private var protein: Double?
    @State private var carbohydrates: Double?
    @State private var fat: Double?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name (optional)", text: $name)
                    MacroInputFields(energy: $energy, protein: $protein, carbohydrates: $carbohydrates, fat: $fat)
                } footer: {
                    Text("Enter the values for what you ate. Use 0 when a value is zero.")
                }
            }
            .navigationTitle("Quick Add")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        guard let energy, let protein, let carbohydrates, let fat else { return }
                        onAdd(name.isEmpty ? "Quick add" : name,
                              Macros(energyKcal: energy, protein: protein, carbohydrates: carbohydrates, fat: fat))
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .disabled(energy == nil || protein == nil || carbohydrates == nil || fat == nil)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
