import SwiftUI
import SwiftData
import Charts
import NutriFitCore
import NutriFitData

/// Week or month of the active profile: a bar per logged day with the target
/// line, averages over logged days only (or the data of a tapped bar), and the
/// list of days to open.
struct HistoryView: View {
    let period: HistoryPeriod
    let targets: NutritionTargets
    @Binding var endDay: DayKey
    let onOpenDay: (DayKey) -> Void

    @Query private var entries: [DiaryEntry]
    @State private var metric: NutrientMetric = .calories
    /// Set when the user taps a bar: that day's data replaces the averages.
    @State private var selectedDate: Date?

    init(profileID: UUID, period: HistoryPeriod, targets: NutritionTargets, endDay: Binding<DayKey>, onOpenDay: @escaping (DayKey) -> Void) {
        self.period = period
        self.targets = targets
        _endDay = endDay
        self.onOpenDay = onOpenDay
        let owner = profileID
        let days = period.days(endingOn: endDay.wrappedValue)
        let lower = days[0].rawValue
        let upper = endDay.wrappedValue.rawValue
        // Always filtered by the profile.
        _entries = Query(filter: #Predicate<DiaryEntry> { $0.profileID == owner && $0.dayValue >= lower && $0.dayValue <= upper })
    }

    private var summary: PeriodSummary {
        var lines: [DayKey: [DiaryLine]] = [:]
        for entry in entries {
            if let day = entry.day { lines[day, default: []].append(entry.line) }
        }
        return PeriodSummary(days: period.days(endingOn: endDay), lines: lines)
    }

    var body: some View {
        let summary = summary
        let target = metric.target(in: targets)
        List {
            Section {
                Picker("Metric", selection: $metric) {
                    ForEach(NutrientMetric.allCases) { metric in
                        Text(metric.displayName).tag(metric)
                    }
                }
                .pickerStyle(.segmented)
                chart(summary, target: target)
                    .frame(height: 210)
                    .accessibilityIdentifier("historyChart")
            } header: {
                rangeHeader(summary)
            } footer: {
                Text("\(summary.loggedDays.count) of \(summary.days.count) days logged. Days without entries are gaps, not 0.\(summary.partialDays > 0 ? " Orange bars include recipes with missing data." : "")")
            }

            if let selected = selectedDay(in: summary) {
                selectedSection(selected)
            } else {
            Section("Daily Average (logged days only)") {
                if let average = summary.average {
                    LabeledContent("Calories", value: NutritionFormat.kcal(average.energyKcal))
                        .accessibilityIdentifier("averageKcal")
                    LabeledContent("Protein", value: NutritionFormat.grams(average.protein))
                    LabeledContent("Carbohydrates", value: NutritionFormat.grams(average.carbohydrates))
                    LabeledContent("Fat", value: NutritionFormat.grams(average.fat))
                    if let within = summary.daysWithinTarget(metric, targets: targets) {
                        LabeledContent("Days within 10% of target", value: "\(within) of \(summary.loggedDays.count)")
                    }
                } else {
                    Text("No entries in this period.").foregroundStyle(.secondary)
                }
            }
            }

            Section("Days") {
                ForEach(summary.days.reversed()) { day in
                    Button {
                        onOpenDay(day.day)
                    } label: {
                        HStack {
                            Text(day.day.startDate().formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)))
                                .foregroundStyle(.primary)
                            Spacer()
                            if let total = day.summary?.total {
                                Text(metric.format(metric.value(of: total)))
                                    .monospacedDigit()
                                    .foregroundStyle(.primary)
                            } else {
                                Text("No entries").foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
        }
    }

    private func selectedDay(in summary: PeriodSummary) -> HistoryDay? {
        guard let selectedDate else { return nil }
        let key = DayKey(date: selectedDate)
        return summary.days.first { $0.day == key }
    }

    /// The data of the tapped bar's day.
    private func selectedSection(_ day: HistoryDay) -> some View {
        Section {
            if let daySummary = day.summary {
                LabeledContent("Calories", value: NutritionFormat.kcal(daySummary.total.energyKcal))
                    .accessibilityIdentifier("selectedDayKcal")
                LabeledContent("Protein", value: NutritionFormat.grams(daySummary.total.protein))
                LabeledContent("Carbohydrates", value: NutritionFormat.grams(daySummary.total.carbohydrates))
                LabeledContent("Fat", value: NutritionFormat.grams(daySummary.total.fat))
                LabeledContent("Entries", value: "\(daySummary.entryCount)")
                if daySummary.hasPartialData {
                    Text("Includes recipes with missing ingredient data: real values are higher.")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            } else {
                Text("No entries this day.").foregroundStyle(.secondary)
            }
            Button("Open This Day") { onOpenDay(day.day) }
            Button("Show Averages") { selectedDate = nil }
        } header: {
            Text(day.day.startDate().formatted(.dateTime.weekday(.wide).day().month(.wide)))
        }
    }

    private func rangeHeader(_ summary: PeriodSummary) -> some View {
        HStack {
            Button {
                endDay = endDay.adding(days: -period.dayCount)
            } label: {
                Image(systemName: "chevron.left")
            }
            .accessibilityLabel("Previous \(period.displayName)")
            Spacer()
            Text("\(range(summary))")
                .textCase(nil)
            Spacer()
            Button {
                endDay = min(endDay.adding(days: period.dayCount), DayKey.today())
            } label: {
                Image(systemName: "chevron.right")
            }
            .disabled(endDay >= DayKey.today())
            .accessibilityLabel("Next \(period.displayName)")
        }
        .buttonStyle(.borderless)
    }

    private func range(_ summary: PeriodSummary) -> String {
        guard let first = summary.days.first?.day, let last = summary.days.last?.day else { return "" }
        let style = Date.FormatStyle.dateTime.day().month(.abbreviated)
        return "\(first.startDate().formatted(style)) – \(last.startDate().formatted(style))"
    }

    private func chart(_ summary: PeriodSummary, target: Double?) -> some View {
        let first = summary.days.first?.day.startDate() ?? Date()
        let end = summary.days.last?.day.adding(days: 1).startDate() ?? Date()
        return Chart {
            ForEach(summary.loggedDays) { day in
                if let daySummary = day.summary {
                    BarMark(
                        x: .value("Day", day.day.startDate(), unit: .day),
                        y: .value(metric.displayName, metric.value(of: daySummary.total))
                    )
                    .foregroundStyle(daySummary.hasPartialData ? Color.orange : Color.accentColor)
                    .opacity(selectedDate == nil || DayKey(date: selectedDate!) == day.day ? 1 : 0.35)
                    .cornerRadius(3)
                }
            }
            if let target {
                RuleMark(y: .value("Target", target))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                    .foregroundStyle(.secondary)
                    .annotation(position: .top, alignment: .trailing) {
                        Text("Target \(metric.format(target))")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
            }
        }
        .chartXScale(domain: first...end)
        .chartXSelection(value: $selectedDate)
        .chartXAxis {
            AxisMarks(values: .stride(by: .day, count: period == .week ? 1 : 5)) { _ in
                AxisGridLine()
                AxisValueLabel(format: period == .week ? .dateTime.weekday(.narrow) : .dateTime.day(), centered: true)
            }
        }
    }
}
