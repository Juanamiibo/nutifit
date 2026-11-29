import SwiftUI
import SwiftData
import Charts

enum HomeSheet: String, Identifiable {
    case logFood, logWater, newRecipe, importRecipe
    var id: String { rawValue }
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
                    CaloriesSummaryCard(consumed: totals.energyKcal, target: profile.target(for: .energy), hasIncompleteEntries: hasIncompleteEntries)
                    MacrosCard(totals: totals, profile: profile)
                    TodayVersusTargetsChart(totals: totals, profile: profile)
                    WeekCaloriesChart(series: weekSeries, target: profile.target(for: .energy))
                    if profile.waterTrackingEnabled {
                        WaterCard(total: waterTotal, target: profile.waterTargetMl) { amount in
                            errors.attempt("Log water") {
                                _ = try DiaryRepository(context: context).addWater(amount, at: Date(), profileID: profile.id)
                            }
                        } onCustom: {
                            sheet = .logWater
                        }
                    }
                    TodayMealsCard(entries: todayEntries)
                    QuickActions(waterEnabled: profile.waterTrackingEnabled) { sheet = $0 }
                    TargetsDisclaimer()
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding()
            }
            .background(Theme.screenBackground)
            .navigationTitle("Hi, \(profile.name)")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Text(Date(), format: .dateTime.weekday(.wide).day().month(.abbreviated))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            .sheet(item: $sheet) { sheet in
                switch sheet {
                case .logFood:
                    LogFoodView(profile: profile, meal: .suggested(for: Date()), date: Date())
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

private struct CaloriesSummaryCard: View {
    var consumed: Double
    var target: Double?
    var hasIncompleteEntries: Bool

    private var progress: TargetProgress { TargetProgress(consumed: consumed, target: target) }

    var body: some View {
        Card(title: "Calories", systemImage: Nutrient.energy.systemImage, tint: Nutrient.energy.color) {
            HStack(spacing: 20) {
                ZStack {
                    ProgressRing(progress: progress.fraction, color: Nutrient.energy.color, lineWidth: 14)
                    VStack(spacing: 0) {
                        Text(Nutrient.energy.format(consumed, withUnit: false))
                            .font(.title2.bold().monospacedDigit())
                        Text("kcal").font(.caption).foregroundStyle(.secondary)
                    }
                }
                .frame(width: 112, height: 112)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Calories logged today")
                .accessibilityValue(accessibilityValue)

                VStack(alignment: .leading, spacing: 6) {
                    if let target = progress.target, let fraction = progress.fraction {
                        Text("of \(Nutrient.energy.format(target)) target")
                            .font(.subheadline)
                        Text(fraction.formatted(.percent.precision(.fractionLength(0))))
                            .font(.title3.weight(.semibold).monospacedDigit())
                            .foregroundStyle(Nutrient.energy.color)
                        if let difference = progress.difference {
                            Text(difference >= 0
                                 ? "\(Nutrient.energy.format(difference)) to target"
                                 : "\(Nutrient.energy.format(-difference)) above target")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    } else {
                        Text("No calorie target set")
                            .font(.subheadline)
                        Text("Add your own target in Profile → Goals & Targets.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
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

    private var accessibilityValue: String {
        if let target = progress.target {
            return "\(Nutrient.energy.format(consumed)) of \(Nutrient.energy.format(target))"
        }
        return Nutrient.energy.format(consumed)
    }
}

private struct MacrosCard: View {
    var totals: Macros
    var profile: Profile

    var body: some View {
        Card(title: "Macronutrients", systemImage: "chart.bar.fill", tint: .primary) {
            ForEach(Nutrient.macros) { nutrient in
                NutrientProgressRow(nutrient: nutrient, consumed: nutrient.value(in: totals), target: profile.target(for: nutrient))
            }
        }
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

private struct TodayMealsCard: View {
    var entries: [DiaryEntry]

    var body: some View {
        Card(title: "Today’s Meals", systemImage: "fork.knife", tint: .primary) {
            if entries.isEmpty {
                Text("Nothing logged yet today.")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(MealType.allCases) { meal in
                    let items = entries.filter { $0.meal == meal }
                    if !items.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Label(meal.label, systemImage: meal.systemImage).font(.subheadline.weight(.semibold))
                                Spacer()
                                Text(Nutrient.energy.format(items.reduce(0) { $0 + $1.energyKcal }))
                                    .font(.subheadline.monospacedDigit())
                                    .foregroundStyle(.secondary)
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
                    }
                }
            }
        }
    }
}

private struct QuickActions: View {
    var waterEnabled: Bool
    var action: (HomeSheet) -> Void

    var body: some View {
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
            button("Log Food", "plus.circle.fill", .orange, .logFood)
            if waterEnabled { button("Log Water", "drop.fill", Theme.water, .logWater) }
            button("New Recipe", "square.and.pencil", .green, .newRecipe)
            button("Import Recipe", "square.and.arrow.down", .blue, .importRecipe)
        }
    }

    private func button(_ title: String, _ image: String, _ color: Color, _ sheet: HomeSheet) -> some View {
        Button { action(sheet) } label: {
            Label(title, systemImage: image)
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: 44)
        }
        .buttonStyle(.bordered)
        .tint(color)
    }
}
