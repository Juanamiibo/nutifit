import SwiftUI
import SwiftData
import Charts

struct DiaryView: View {
    enum Period: String, CaseIterable, Identifiable {
        case daily = "Daily", weekly = "Weekly", monthly = "Monthly"
        var id: String { rawValue }
    }

    let profile: Profile
    @State private var period: Period = .daily
    @State private var date = Date()

    var body: some View {
        NavigationStack {
            Group {
                switch period {
                case .daily:
                    DailyDiaryView(profile: profile, date: $date)
                case .weekly:
                    HistoryView(profile: profile, period: .week, anchor: date, onAnchorChange: { date = $0 }) { day in
                        date = day
                        period = .daily
                    }
                case .monthly:
                    HistoryView(profile: profile, period: .month, anchor: date, onAnchorChange: { date = $0 }) { day in
                        date = day
                        period = .daily
                    }
                }
            }
            .safeAreaInset(edge: .top) {
                Picker("Period", selection: $period) {
                    ForEach(Period.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
                .padding(.bottom, 6)
                .background(.bar)
            }
            .navigationTitle("Diary")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink {
                        CustomMealsView(profile: profile)
                    } label: {
                        Label("My Meals", systemImage: "takeoutbag.and.cup.and.straw")
                    }
                }
            }
        }
    }
}

// MARK: - Daily

private enum DailySheet: Identifiable {
    case log(MealType), edit(DiaryEntry), water
    var id: String {
        switch self {
        case .log(let meal): return "log-\(meal.rawValue)"
        case .edit(let entry): return "edit-\(entry.id)"
        case .water: return "water"
        }
    }
}

struct DailyDiaryView: View {
    let profile: Profile
    @Binding var date: Date
    @Environment(\.modelContext) private var context
    @Environment(ErrorCenter.self) private var errors
    @Query private var entries: [DiaryEntry]
    @Query private var water: [WaterEntry]
    @State private var sheet: DailySheet?
    @State private var pendingDeletion: DiaryEntry?
    @State private var pendingWaterDeletion: WaterEntry?
    @State private var mealToSave: MealType?
    @State private var newMealName = ""

    init(profile: Profile, date: Binding<Date>) {
        self.profile = profile
        _date = date
        let profileID = profile.id
        let interval = NutritionAggregator.dayInterval(containing: date.wrappedValue, calendar: .current)
        let start = interval.start, end = interval.end
        _entries = Query(filter: #Predicate<DiaryEntry> { $0.profileID == profileID && $0.loggedAt >= start && $0.loggedAt < end },
                         sort: \DiaryEntry.loggedAt)
        _water = Query(filter: #Predicate<WaterEntry> { $0.profileID == profileID && $0.loggedAt >= start && $0.loggedAt < end },
                       sort: \WaterEntry.loggedAt)
    }

    private var totals: Macros { Macros.sum(entries.map(\.macros)) }

    var body: some View {
        List {
            Section {
                DayNavigator(date: $date)
            }
            Section {
                MacroGrid(macros: totals, caption: "Total for the day")
                ForEach(Nutrient.allCases) { nutrient in
                    NutrientProgressRow(nutrient: nutrient, consumed: nutrient.value(in: totals), target: profile.target(for: nutrient))
                }
                if entries.contains(where: { $0.status == .partial }) {
                    Label("Some entries are missing data; the real total may be higher.", systemImage: NutritionStatus.partial.systemImage)
                        .font(.caption).foregroundStyle(NutritionStatus.partial.color)
                }
            }

            ForEach(MealType.allCases) { meal in
                let items = entries.filter { $0.meal == meal }
                Section {
                    ForEach(items) { entry in
                        Button { sheet = .edit(entry) } label: { EntryRow(entry: entry) }
                            .buttonStyle(.plain)
                            .swipeActions {
                                Button(role: .destructive) { pendingDeletion = entry } label: { Label("Delete", systemImage: "trash") }
                            }
                    }
                    Button { sheet = .log(meal) } label: {
                        Label("Add to \(meal.label)", systemImage: "plus")
                    }
                } header: {
                    HStack {
                        Label(meal.label, systemImage: meal.systemImage)
                        Spacer()
                        if !items.isEmpty {
                            Text(Nutrient.energy.format(items.reduce(0) { $0 + $1.energyKcal }))
                                .monospacedDigit()
                            Menu {
                                Button {
                                    newMealName = "My \(meal.label.lowercased())"
                                    mealToSave = meal
                                } label: {
                                    Label("Save as Custom Meal", systemImage: "square.and.arrow.down")
                                }
                            } label: {
                                Image(systemName: "ellipsis.circle")
                            }
                            .accessibilityLabel("\(meal.label) options")
                        }
                    }
                }
            }

            if profile.waterTrackingEnabled {
                Section {
                    NutrientlessProgress(value: water.reduce(0) { $0 + $1.milliliters }, target: profile.waterTargetMl)
                    ForEach(water) { entry in
                        HStack {
                            Text(entry.loggedAt, format: .dateTime.hour().minute())
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text(Formatting.milliliters(entry.milliliters)).monospacedDigit()
                        }
                        .swipeActions {
                            Button(role: .destructive) { pendingWaterDeletion = entry } label: { Label("Delete", systemImage: "trash") }
                        }
                    }
                    Button { sheet = .water } label: { Label("Add Water", systemImage: "drop.fill") }
                        .tint(Theme.water)
                } header: {
                    Label("Water", systemImage: "drop.fill")
                }
            }
        }
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .log(let meal): LogFoodView(profile: profile, meal: meal, date: loggingDate)
            case .edit(let entry): EditEntrySheet(entry: entry)
            case .water: WaterEntrySheet(profile: profile, date: date)
            }
        }
        .confirmationDialog("Delete “\(pendingDeletion?.name ?? "")”?", isPresented: Binding(get: { pendingDeletion != nil }, set: { if !$0 { pendingDeletion = nil } }), titleVisibility: .visible) {
            Button("Delete Entry", role: .destructive) {
                if let entry = pendingDeletion {
                    errors.attempt("Delete entry") { try DiaryRepository(context: context).delete(entry) }
                }
                pendingDeletion = nil
            }
        }
        .confirmationDialog("Delete this water entry?", isPresented: Binding(get: { pendingWaterDeletion != nil }, set: { if !$0 { pendingWaterDeletion = nil } }), titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                if let entry = pendingWaterDeletion {
                    errors.attempt("Delete water") { try DiaryRepository(context: context).delete(entry) }
                }
                pendingWaterDeletion = nil
            }
        }
        .alert("Save as Custom Meal", isPresented: Binding(get: { mealToSave != nil }, set: { if !$0 { mealToSave = nil } })) {
            TextField("Name", text: $newMealName)
            Button("Save") { saveCustomMeal() }
            Button("Cancel", role: .cancel) { mealToSave = nil }
        } message: {
            Text("Saves these items and amounts so you can log them again in one tap.")
        }
    }

    /// When logging for another day, keep the current time of day on that date.
    private var loggingDate: Date {
        let calendar = Calendar.current
        let now = Date()
        if calendar.isDate(date, inSameDayAs: now) { return now }
        let time = calendar.dateComponents([.hour, .minute], from: now)
        return calendar.date(bySettingHour: time.hour ?? 12, minute: time.minute ?? 0, second: 0, of: date) ?? date
    }

    private func saveCustomMeal() {
        guard let meal = mealToSave else { return }
        let repository = DiaryRepository(context: context)
        let components = repository.components(from: entries.filter { $0.meal == meal })
        errors.attempt("Save custom meal") {
            _ = try repository.saveCustomMeal(name: newMealName, components: components, profileID: profile.id)
        }
        mealToSave = nil
    }
}

private struct EntryRow: View {
    let entry: DiaryEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(entry.name).lineLimit(1)
                if entry.status != .complete {
                    Image(systemName: entry.status.systemImage)
                        .foregroundStyle(entry.status.color)
                        .font(.caption)
                        .accessibilityLabel(entry.status.label)
                }
                Spacer()
                Text(entry.amountDescription).foregroundStyle(.secondary).font(.subheadline)
            }
            HStack {
                MacroLine(macros: entry.macros, compact: true)
                Spacer()
                Text(entry.loggedAt, format: .dateTime.hour().minute()).font(.caption2).foregroundStyle(.tertiary)
            }
        }
        .contentShape(Rectangle())
    }
}

private struct DayNavigator: View {
    @Binding var date: Date

    var body: some View {
        HStack {
            Button { shift(-1) } label: { Image(systemName: "chevron.left") }
                .accessibilityLabel("Previous day")
            Spacer()
            DatePicker("Day", selection: $date, displayedComponents: .date)
                .labelsHidden()
            if !Calendar.current.isDateInToday(date) {
                Button("Today") { date = Date() }.font(.subheadline)
            }
            Spacer()
            Button { shift(1) } label: { Image(systemName: "chevron.right") }
                .accessibilityLabel("Next day")
        }
        .buttonStyle(.borderless)
    }

    private func shift(_ days: Int) {
        date = Calendar.current.date(byAdding: .day, value: days, to: date) ?? date
    }
}

// MARK: - Weekly / Monthly

struct HistoryView: View {
    enum PeriodKind {
        case week, month

        var axisStride: Int { self == .week ? 1 : 7 }
        var axisFormat: Date.FormatStyle {
            self == .week ? Date.FormatStyle().weekday(.narrow) : Date.FormatStyle().day()
        }
    }

    let profile: Profile
    let period: PeriodKind
    let anchor: Date
    var onAnchorChange: (Date) -> Void
    var onSelectDay: (Date) -> Void
    @Query private var entries: [DiaryEntry]
    @Query private var water: [WaterEntry]
    private let interval: DateInterval

    init(profile: Profile, period: PeriodKind, anchor: Date, onAnchorChange: @escaping (Date) -> Void, onSelectDay: @escaping (Date) -> Void) {
        self.profile = profile
        self.period = period
        self.anchor = anchor
        self.onAnchorChange = onAnchorChange
        self.onSelectDay = onSelectDay
        let calendar = Calendar.current
        let interval = period == .week
            ? NutritionAggregator.weekInterval(containing: anchor, calendar: calendar)
            : NutritionAggregator.monthInterval(containing: anchor, calendar: calendar)
        self.interval = interval
        let profileID = profile.id
        let start = interval.start, end = interval.end
        _entries = Query(filter: #Predicate<DiaryEntry> { $0.profileID == profileID && $0.loggedAt >= start && $0.loggedAt < end })
        _water = Query(filter: #Predicate<WaterEntry> { $0.profileID == profileID && $0.loggedAt >= start && $0.loggedAt < end })
    }

    private var series: [DaySummary] {
        NutritionAggregator.dailySeries(
            items: entries.map { LoggedNutrition(date: $0.loggedAt, macros: $0.macros, status: $0.status) },
            water: water.map { (date: $0.loggedAt, milliliters: $0.milliliters) },
            in: interval,
            calendar: .current
        )
    }

    var body: some View {
        let days = series
        let logged = days.filter(\.hasEntries)
        let average = NutritionAggregator.average(of: days)

        List {
            Section {
                HStack {
                    Button { shift(-1) } label: { Image(systemName: "chevron.left") }
                        .accessibilityLabel(period == .week ? "Previous week" : "Previous month")
                    Spacer()
                    Text(title).font(.headline)
                    Spacer()
                    Button { shift(1) } label: { Image(systemName: "chevron.right") }
                        .accessibilityLabel(period == .week ? "Next week" : "Next month")
                }
                .buttonStyle(.borderless)
            }

            Section {
                PeriodCaloriesChart(series: days, target: profile.target(for: .energy), period: period)
                    .listRowInsets(EdgeInsets(top: 12, leading: 12, bottom: 12, trailing: 12))
            } header: {
                Text("Calories")
            }

            Section {
                MacrosByDayChart(series: days, period: period)
                    .listRowInsets(EdgeInsets(top: 12, leading: 12, bottom: 12, trailing: 12))
            } header: {
                Text("Macronutrients")
            }

            Section {
                if logged.isEmpty {
                    Text("Nothing logged in this period.").foregroundStyle(.secondary)
                } else {
                    MacroGrid(macros: average, caption: "Average per logged day (\(logged.count) of \(days.count) days)")
                    ForEach(Nutrient.allCases) { nutrient in
                        NutrientProgressRow(nutrient: nutrient, consumed: nutrient.value(in: average), target: profile.target(for: nutrient))
                    }
                }
            } header: {
                Text("Daily Average")
            } footer: {
                if !logged.isEmpty { TargetsDisclaimer() }
            }

            if profile.waterTrackingEnabled {
                Section("Water") {
                    Chart(days) { day in
                        BarMark(x: .value("Day", day.day, unit: .day), y: .value("ml", day.waterMl))
                            .foregroundStyle(Theme.water.gradient)
                    }
                    .frame(height: 140)
                    if let target = profile.waterTargetMl {
                        LabeledContent("Average", value: "\(Formatting.milliliters(NutritionAggregator.averageWater(of: days))) of \(Formatting.milliliters(target))")
                    } else {
                        LabeledContent("Average", value: Formatting.milliliters(NutritionAggregator.averageWater(of: days)))
                    }
                }
            }

            Section("Days") {
                ForEach(days.reversed().filter { $0.hasEntries || $0.waterMl > 0 }) { day in
                    Button { onSelectDay(day.day) } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Text(day.day, format: .dateTime.weekday(.abbreviated).day().month(.abbreviated))
                                    .foregroundStyle(.primary)
                                if day.status != .complete && day.hasEntries {
                                    Image(systemName: day.status.systemImage).foregroundStyle(day.status.color).font(.caption)
                                }
                                Spacer()
                                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                            }
                            if day.hasEntries { MacroLine(macros: day.macros, compact: true) }
                        }
                    }
                }
            }
        }
    }

    private var title: String {
        if period == .month {
            return interval.start.formatted(.dateTime.month(.wide).year())
        }
        let end = Calendar.current.date(byAdding: .day, value: -1, to: interval.end) ?? interval.end
        return "\(interval.start.formatted(.dateTime.day().month(.abbreviated))) – \(end.formatted(.dateTime.day().month(.abbreviated)))"
    }

    private func shift(_ amount: Int) {
        let component: Calendar.Component = period == .week ? .weekOfYear : .month
        onAnchorChange(Calendar.current.date(byAdding: component, value: amount, to: anchor) ?? anchor)
    }
}

private struct PeriodCaloriesChart: View {
    let series: [DaySummary]
    let target: Double?
    let period: HistoryView.PeriodKind

    var body: some View {
        Chart {
            ForEach(series) { day in
                BarMark(x: .value("Day", day.day, unit: .day), y: .value("Calories", day.macros.energyKcal))
                    .foregroundStyle(Nutrient.energy.color.gradient)
                    .accessibilityLabel(day.day.formatted(.dateTime.weekday().day().month()))
                    .accessibilityValue(Nutrient.energy.format(day.macros.energyKcal))
            }
            if let target {
                RuleMark(y: .value("Target", target))
                    .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                    .foregroundStyle(.secondary)
                    .annotation(position: .top, alignment: .leading) {
                        Text("Target \(Nutrient.energy.format(target))").font(.caption2).foregroundStyle(.secondary)
                    }
            }
        }
        .chartXAxis {
            AxisMarks(values: .stride(by: .day, count: period.axisStride)) { _ in
                AxisGridLine()
                AxisValueLabel(format: period.axisFormat, centered: period == .week)
            }
        }
        .frame(height: 190)
    }
}

/// Stacked protein/carbs/fat per day.
private struct MacrosByDayChart: View {
    let series: [DaySummary]
    let period: HistoryView.PeriodKind

    private struct Point: Identifiable {
        let day: Date
        let nutrient: Nutrient
        let grams: Double
        var id: String { "\(day.timeIntervalSince1970)-\(nutrient.rawValue)" }
    }

    private var points: [Point] {
        series.flatMap { day in
            Nutrient.macros.map { Point(day: day.day, nutrient: $0, grams: $0.value(in: day.macros)) }
        }
    }

    var body: some View {
        Chart(points) { point in
            BarMark(x: .value("Day", point.day, unit: .day), y: .value("Grams", point.grams))
                .foregroundStyle(by: .value("Nutrient", point.nutrient.label))
        }
        .chartForegroundStyleScale([
            Nutrient.protein.label: Nutrient.protein.color,
            Nutrient.carbohydrates.label: Nutrient.carbohydrates.color,
            Nutrient.fat.label: Nutrient.fat.color
        ])
        .chartXAxis {
            AxisMarks(values: .stride(by: .day, count: period.axisStride)) { _ in
                AxisGridLine()
                AxisValueLabel(format: period.axisFormat, centered: period == .week)
            }
        }
        .chartYAxisLabel("g")
        .frame(height: 190)
    }
}

// MARK: - Custom meals

struct CustomMealsView: View {
    let profile: Profile
    @Environment(\.modelContext) private var context
    @Environment(ErrorCenter.self) private var errors
    @Query private var meals: [CustomMeal]
    @State private var editing: CustomMeal?
    @State private var creating = false
    @State private var pendingDeletion: CustomMeal?

    init(profile: Profile) {
        self.profile = profile
        let profileID = profile.id
        _meals = Query(filter: #Predicate<CustomMeal> { $0.profileID == profileID }, sort: \CustomMeal.name)
    }

    var body: some View {
        List {
            if meals.isEmpty {
                ContentUnavailableView {
                    Label("No Custom Meals", systemImage: "takeoutbag.and.cup.and.straw")
                } description: {
                    Text("Combine foods and recipes you often eat together, then log them in one tap.")
                } actions: {
                    Button("Create Meal") { creating = true }.buttonStyle(.borderedProminent)
                }
                .listRowBackground(Color.clear)
            }
            ForEach(meals) { meal in
                let total = NutritionEngine.mealTotal(meal.components)
                Button { editing = meal } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(meal.name).font(.headline).foregroundStyle(.primary)
                            Spacer()
                            NutritionStatusBadge(status: total.status)
                        }
                        Text("\(meal.components.count) items").font(.caption).foregroundStyle(.secondary)
                        MacroLine(macros: total.macros, compact: true)
                    }
                }
                .swipeActions {
                    Button(role: .destructive) { pendingDeletion = meal } label: { Label("Delete", systemImage: "trash") }
                }
            }
        }
        .navigationTitle("My Meals")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { creating = true } label: { Image(systemName: "plus") }.accessibilityLabel("Create meal")
            }
        }
        .sheet(isPresented: $creating) { CustomMealEditor(profile: profile, meal: nil) }
        .sheet(item: $editing) { meal in CustomMealEditor(profile: profile, meal: meal) }
        .confirmationDialog("Delete “\(pendingDeletion?.name ?? "")”?", isPresented: Binding(get: { pendingDeletion != nil }, set: { if !$0 { pendingDeletion = nil } }), titleVisibility: .visible) {
            Button("Delete Meal", role: .destructive) {
                if let meal = pendingDeletion {
                    errors.attempt("Delete meal") {
                        context.delete(meal)
                        try context.save()
                    }
                }
                pendingDeletion = nil
            }
        } message: {
            Text("Entries already logged in your diary are kept.")
        }
    }
}

struct CustomMealEditor: View {
    private enum Picking: Identifiable {
        case food, recipe, quick
        var id: Int { hashValue }
    }

    let profile: Profile
    let meal: CustomMeal?
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(ErrorCenter.self) private var errors
    @Query(sort: \Recipe.title) private var recipes: [Recipe]
    @State private var name: String
    @State private var components: [MealComponent]
    @State private var picking: Picking?
    @State private var pendingItem: SelectedLogItem?

    init(profile: Profile, meal: CustomMeal?) {
        self.profile = profile
        self.meal = meal
        _name = State(initialValue: meal?.name ?? "")
        _components = State(initialValue: meal?.components ?? [])
    }

    var body: some View {
        let total = NutritionEngine.mealTotal(components)
        NavigationStack {
            Form {
                Section { TextField("Meal name", text: $name) }
                Section {
                    ForEach(components) { component in
                        VStack(alignment: .leading, spacing: 2) {
                            HStack {
                                Text(component.item.displayName)
                                Spacer()
                                Text(component.unit.format(component.quantity)).foregroundStyle(.secondary)
                            }
                            MacroLine(macros: NutritionEngine.portion(of: component.item, quantity: component.quantity, unit: component.unit).macros, compact: true)
                        }
                    }
                    .onDelete { components.remove(atOffsets: $0) }
                    Menu {
                        Button { picking = .food } label: { Label("Food", systemImage: "carrot") }
                        Button { picking = .recipe } label: { Label("Recipe", systemImage: "book") }
                    } label: {
                        Label("Add Item", systemImage: "plus.circle.fill")
                    }
                } header: {
                    Text("Items")
                }
                Section {
                    HStack {
                        Text("Whole meal")
                        Spacer()
                        NutritionStatusBadge(status: total.status)
                    }
                    if let macros = total.macros { MacroGrid(macros: macros) }
                    if !total.incompleteComponents.isEmpty {
                        Text("Not included: \(total.incompleteComponents.joined(separator: ", "))").font(.caption).foregroundStyle(.orange)
                    }
                } header: {
                    Text("Nutrition")
                }
            }
            .navigationTitle(meal == nil ? "New Meal" : "Edit Meal")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        let ok = errors.attempt("Save meal") {
                            _ = try DiaryRepository(context: context).saveCustomMeal(name: name, components: components, profileID: profile.id, existing: meal)
                        }
                        if ok { dismiss() }
                    }
                }
            }
            .sheet(item: $picking) { picking in
                switch picking {
                case .food:
                    FoodPickerView(initialQuery: "") { food in
                        pendingItem = SelectedLogItem(item: .food(food), defaultUnit: food.basis.baseUnit)
                    }
                case .recipe, .quick:
                    RecipePickerSheet(recipes: recipes) { recipe in
                        pendingItem = SelectedLogItem(item: .recipe(RecipeSnapshot(recipeID: recipe.id, content: recipe.content)), defaultUnit: .serving)
                    }
                }
            }
            .sheet(item: $pendingItem) { selection in
                ComponentAmountSheet(selection: selection) { quantity, unit in
                    components.append(MealComponent(item: selection.item, quantity: quantity, unit: unit))
                }
            }
            .errorAlert(errors)
        }
    }
}

private struct RecipePickerSheet: View {
    let recipes: [Recipe]
    var onSelect: (Recipe) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    var body: some View {
        let tokens = TextNormalizer.normalize(query).split(separator: " ").map(String.init)
        NavigationStack {
            List(recipes.filter { recipe in tokens.allSatisfy { recipe.searchText.contains($0) } }) { recipe in
                Button {
                    onSelect(recipe)
                    dismiss()
                } label: {
                    VStack(alignment: .leading) {
                        Text(recipe.title).foregroundStyle(.primary)
                        MacroLine(macros: recipe.perServing, compact: true)
                    }
                }
            }
            .searchable(text: $query)
            .navigationTitle("Choose Recipe")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
    }
}

private struct ComponentAmountSheet: View {
    let selection: SelectedLogItem
    var onAdd: (Double, MeasurementUnit) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var quantity: Double?
    @State private var unit: MeasurementUnit

    init(selection: SelectedLogItem, onAdd: @escaping (Double, MeasurementUnit) -> Void) {
        self.selection = selection
        self.onAdd = onAdd
        _unit = State(initialValue: selection.defaultUnit)
        _quantity = State(initialValue: selection.defaultUnit == .serving ? 1 : nil)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section(selection.item.displayName) {
                    AmountInput(item: selection.item, quantity: $quantity, unit: $unit)
                }
            }
            .navigationTitle("Amount")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        if let quantity { onAdd(quantity, unit) }
                        dismiss()
                    }
                    .disabled((quantity ?? 0) <= 0)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
