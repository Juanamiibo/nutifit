import SwiftUI
import SwiftData
import Charts

enum HomeSheet: Identifiable {
    case logMeal(MealType), logWater, newRecipe, importRecipe

    var id: String {
        switch self {
        case .logMeal(let meal): return "meal-\(meal.rawValue)"
        case .logWater: return "water"
        case .newRecipe: return "new-recipe"
        case .importRecipe: return "import"
        }
    }
}

extension MealType {
    /// Meal preselected when logging, based on the time of day.
    static func suggested(for date: Date, calendar: Calendar = .current) -> MealType {
        switch calendar.component(.hour, from: date) {
        case ..<11: return .breakfast
        case ..<16: return .lunch
        case ..<19: return .snack
        default: return .dinner
        }
    }
}

/// Home is action-first (docs/ITERACIONES.md, iteration 1): today's totals and the
/// four "log a meal" buttons are visible without scrolling; trends come after.
struct HomeView: View {
    let profile: Profile
    @Environment(ErrorCenter.self) private var errors
    @Environment(\.modelContext) private var context
    @Query private var todayEntries: [DiaryEntry]
    @Query private var weekEntries: [DiaryEntry]
    @Query private var todayWater: [WaterEntry]
    @State private var sheet: HomeSheet?
    private let weekInterval: DateInterval

    init(profile: Profile) {
        self.profile = profile
        let profileID = profile.id
        let calendar = Calendar.current
        let today = NutritionAggregator.dayInterval(containing: Date(), calendar: calendar)
        let start = today.start, end = today.end
        let weekStart = calendar.date(byAdding: .day, value: -6, to: start) ?? start
        weekInterval = DateInterval(start: weekStart, end: end)
        _todayEntries = Query(filter: #Predicate<DiaryEntry> { $0.profileID == profileID && $0.loggedAt >= start && $0.loggedAt < end },
                              sort: \DiaryEntry.loggedAt)
        _weekEntries = Query(filter: #Predicate<DiaryEntry> { $0.profileID == profileID && $0.loggedAt >= weekStart && $0.loggedAt < end })
        _todayWater = Query(filter: #Predicate<WaterEntry> { $0.profileID == profileID && $0.loggedAt >= start && $0.loggedAt < end })
    }

    private var totals: Macros { Macros.sum(todayEntries.map(\.macros)) }
    private var hasIncompleteEntries: Bool { todayEntries.contains { $0.status == .partial } }
    private var waterTotal: Double { todayWater.reduce(0) { $0 + $1.milliliters } }

    private var weekSeries: [DaySummary] {
        NutritionAggregator.dailySeries(
            items: weekEntries.map { LoggedNutrition(date: $0.loggedAt, macros: $0.macros, status: $0.status) },
            in: weekInterval,
            calendar: .current
        )
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: Theme.spacing) {
                    TodaySummaryCard(totals: totals, profile: profile, hasIncompleteEntries: hasIncompleteEntries)
                    LogMealCard(entries: todayEntries) { sheet = .logMeal($0) }
                    if profile.waterTrackingEnabled {
                        WaterCard(total: waterTotal, target: profile.waterTargetMl) { amount in
                            errors.attempt("Log water") {
                                _ = try DiaryRepository(context: context).addWater(amount, at: Date(), profileID: profile.id)
                            }
                        } onCustom: {
                            sheet = .logWater
                        }
                    }
                    TodayMealsCard(entries: todayEntries) { sheet = .logMeal($0) }
                    Text("Trends")
                        .font(.title3.bold())
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, 8)
                    TodayVersusTargetsChart(totals: totals, profile: profile)
                    WeekCaloriesChart(series: weekSeries, target: profile.target(for: .energy))
                    TargetsDisclaimer()
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding()
            }
            .background(Theme.screenBackground)
            .navigationTitle("Hi, \(profile.name)")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button { sheet = .logMeal(.suggested(for: Date())) } label: { Label("Log Food", systemImage: "fork.knife") }
                        if profile.waterTrackingEnabled {
                            Button { sheet = .logWater } label: { Label("Log Water", systemImage: "drop.fill") }
                        }
                        Divider()
                        Button { sheet = .newRecipe } label: { Label("New Recipe", systemImage: "square.and.pencil") }
                        Button { sheet = .importRecipe } label: { Label("Import Recipe", systemImage: "square.and.arrow.down") }
                    } label: {
                        Image(systemName: "plus.circle.fill").font(.title2)
                    }
                    .accessibilityLabel("Add")
                }
            }
            .sheet(item: $sheet) { sheet in
                switch sheet {
                case .logMeal(let meal):
                    MealLoggerView(profile: profile, meal: meal, date: Date())
                case .logWater:
                    WaterEntrySheet(profile: profile, date: Date())
                case .newRecipe:
                    RecipeEditorView(mode: .create, profile: profile)
                case .importRecipe:
                    ImportHubView(profile: profile)
                }
            }
        }
    }
}

// MARK: - Cards

/// Compact "Today": calories ring and the three macros, in one card.
private struct TodaySummaryCard: View {
    var totals: Macros
    var profile: Profile
    var hasIncompleteEntries: Bool

    private var energy: TargetProgress { TargetProgress(consumed: totals.energyKcal, target: profile.target(for: .energy)) }

    private var energyAccessibilityValue: String {
        if let target = energy.target {
            return "\(Nutrient.energy.format(totals.energyKcal)) of \(Nutrient.energy.format(target))"
        }
        return Nutrient.energy.format(totals.energyKcal)
    }

    var body: some View {
        Card {
            HStack(alignment: .center, spacing: 16) {
                ZStack {
                    ProgressRing(progress: energy.fraction, color: Nutrient.energy.color, lineWidth: 10)
                    VStack(spacing: 0) {
                        Text(Nutrient.energy.format(totals.energyKcal, withUnit: false))
                            .font(.headline.monospacedDigit())
                        Text(energy.target.map { "of \(Nutrient.energy.format($0, withUnit: false))" } ?? "kcal")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(width: 86, height: 86)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Calories today")
                .accessibilityValue(energyAccessibilityValue)

                VStack(spacing: 8) {
                    ForEach(Nutrient.macros) { nutrient in
                        NutrientProgressRow(nutrient: nutrient, consumed: nutrient.value(in: totals), target: profile.target(for: nutrient))
                    }
                }
            }
            if hasIncompleteEntries {
                Label("Some entries are missing nutrition data, so the real total may be higher.", systemImage: NutritionStatus.partial.systemImage)
                    .font(.caption)
                    .foregroundStyle(NutritionStatus.partial.color)
            }
        }
    }
}

/// The main action: four big buttons, one per meal. The meal for the current time is highlighted.
private struct LogMealCard: View {
    var entries: [DiaryEntry]
    var onLog: (MealType) -> Void

    private func detail(for meal: MealType) -> String {
        let items = entries.filter { $0.meal == meal }
        guard !items.isEmpty else { return "Add" }
        return Nutrient.energy.format(items.reduce(0) { $0 + $1.energyKcal })
    }

    var body: some View {
        let suggested = MealType.suggested(for: Date())
        Card(title: "Log a Meal", systemImage: "fork.knife", tint: .primary) {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                ForEach(MealType.allCases) { meal in
                    MealButton(meal: meal, detail: detail(for: meal), isSuggested: meal == suggested) { onLog(meal) }
                }
            }
        }
    }
}

private struct MealButton: View {
    var meal: MealType
    var detail: String
    var isSuggested: Bool
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: meal.systemImage)
                    .font(.title3)
                    .frame(width: 28)
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 4) {
                        Text(meal.label).font(.subheadline.weight(.semibold))
                        if isSuggested {
                            Text("Now")
                                .font(.caption2.weight(.bold))
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(Color.white.opacity(0.25), in: Capsule())
                        }
                    }
                    Text(detail).font(.caption).opacity(0.85).monospacedDigit()
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: 58)
            .foregroundStyle(isSuggested ? Color.white : Color.primary)
            .background(isSuggested ? Color.accentColor : Color(.tertiarySystemFill),
                        in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Log \(meal.label), \(detail)")
    }
}

/// Grouped bars: logged (solid) vs. the user's own target (light) for each macro.
private struct TodayVersusTargetsChart: View {
    var totals: Macros
    var profile: Profile

    private struct Point: Identifiable {
        let nutrient: Nutrient
        let series: String
        let grams: Double
        var id: String { nutrient.rawValue + series }
        var opacity: Double { series == "Target" ? 0.3 : 1 }
        var accessibilityText: String { "\(nutrient.longLabel), \(series.lowercased())" }
    }

    private var points: [Point] {
        Nutrient.macros.flatMap { nutrient -> [Point] in
            var result = [Point(nutrient: nutrient, series: "Logged", grams: nutrient.value(in: totals))]
            if let target = profile.target(for: nutrient) {
                result.append(Point(nutrient: nutrient, series: "Target", grams: target))
            }
            return result
        }
    }

    var body: some View {
        Card(title: "Today vs. Your Targets", systemImage: "chart.bar.xaxis", tint: .primary) {
            Chart(points) { point in
                BarMark(
                    x: .value("Nutrient", point.nutrient.label),
                    y: .value("Grams", point.grams)
                )
                .foregroundStyle(point.nutrient.color.opacity(point.opacity))
                .position(by: .value("Series", point.series))
                .annotation(position: .top, spacing: 2) {
                    Text(point.nutrient.format(point.grams, withUnit: false))
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                .accessibilityLabel(point.accessibilityText)
                .accessibilityValue(point.nutrient.format(point.grams))
            }
            .chartYAxisLabel("g")
            .frame(height: 190)
            HStack(spacing: 16) {
                legend(opacity: 1, text: "Logged")
                legend(opacity: 0.3, text: "Your target")
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }

    private func legend(opacity: Double, text: String) -> some View {
        HStack(spacing: 4) {
            RoundedRectangle(cornerRadius: 2).fill(Color.gray.opacity(opacity)).frame(width: 12, height: 12)
            Text(text)
        }
    }
}

/// Last 7 days of calories with the user's target as a dashed line.
struct WeekCaloriesChart: View {
    var series: [DaySummary]
    var target: Double?
    var title = "Calories, Last 7 Days"

    var body: some View {
        Card(title: title, systemImage: Nutrient.energy.systemImage, tint: Nutrient.energy.color) {
            Chart {
                ForEach(series) { day in
                    BarMark(
                        x: .value("Day", day.day, unit: .day),
                        y: .value("Calories", day.macros.energyKcal)
                    )
                    .foregroundStyle(Nutrient.energy.color.gradient)
                    .cornerRadius(4)
                    .accessibilityLabel(day.day.formatted(.dateTime.weekday(.wide)))
                    .accessibilityValue(Nutrient.energy.format(day.macros.energyKcal))
                }
                if let target {
                    RuleMark(y: .value("Target", target))
                        .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                        .foregroundStyle(.secondary)
                        .annotation(position: .top, alignment: .leading) {
                            Text("Target \(Nutrient.energy.format(target))")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                }
            }
            .chartXAxis {
                AxisMarks(values: .stride(by: .day)) { _ in
                    AxisValueLabel(format: .dateTime.weekday(.narrow), centered: true)
                }
            }
            .frame(height: 180)
        }
    }
}

private struct WaterCard: View {
    var total: Double
    var target: Double?
    var onAdd: (Double) -> Void
    var onCustom: () -> Void

    var body: some View {
        Card(title: "Water", systemImage: "drop.fill", tint: Theme.water) {
            NutrientlessProgress(value: total, target: target)
            HStack {
                ForEach([250.0, 500.0], id: \.self) { amount in
                    Button("+\(Int(amount)) ml") { onAdd(amount) }
                        .buttonStyle(.bordered)
                        .tint(Theme.water)
                }
                Button("Other…", action: onCustom)
                    .buttonStyle(.bordered)
                Spacer()
            }
        }
    }
}

/// Water progress bar (shared by Home and Diary).
struct NutrientlessProgress: View {
    var value: Double
    var target: Double?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(Formatting.milliliters(value))
                    .font(.title3.weight(.semibold).monospacedDigit())
                if let target, target > 0 {
                    Text("of \(Formatting.milliliters(target))")
                        .foregroundStyle(.secondary)
                }
            }
            if let target, target > 0 {
                ProgressView(value: min(value / target, 1))
                    .tint(Theme.water)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// What was eaten today, per meal. Tapping a meal reopens it to add more.
private struct TodayMealsCard: View {
    var entries: [DiaryEntry]
    var onOpen: (MealType) -> Void

    var body: some View {
        if !entries.isEmpty {
            Card(title: "Eaten Today", systemImage: "list.bullet", tint: .primary) {
                ForEach(MealType.allCases) { meal in
                    let items = entries.filter { $0.meal == meal }
                    if !items.isEmpty {
                        Button { onOpen(meal) } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Label(meal.label, systemImage: meal.systemImage).font(.subheadline.weight(.semibold))
                                    Spacer()
                                    Text(Nutrient.energy.format(items.reduce(0) { $0 + $1.energyKcal }))
                                        .font(.subheadline.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                    Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                                }
                                ForEach(items) { entry in
                                    HStack {
                                        Text(entry.name).lineLimit(1)
                                        if entry.status != .complete {
                                            Image(systemName: entry.status.systemImage)
                                                .foregroundStyle(entry.status.color)
                                                .accessibilityLabel(entry.status.label)
                                        }
                                        Spacer()
                                        Text(entry.amountDescription).foregroundStyle(.secondary)
                                    }
                                    .font(.footnote)
                                }
                            }
                            .padding(.vertical, 2)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }
}
