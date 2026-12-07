import SwiftUI
import SwiftData
import NutriFitCore
import NutriFitData

/// The food diary of the active profile: one day with its four meals, or the
/// week / month history with charts.
struct DiaryView: View {
    enum Mode: String, CaseIterable, Identifiable {
        case day = "Day"
        case week = "Week"
        case month = "Month"
        var id: String { rawValue }
    }

    let profile: Profile
    @State private var mode: Mode = .day
    @State private var day = DayKey.today()
    @State private var historyEnd = DayKey.today()
    @State private var addingTo: MealType?

    var body: some View {
        NavigationStack {
            content
                .navigationTitle("Diary")
                .navigationBarTitleDisplayMode(.inline)
                .safeAreaInset(edge: .top, spacing: 0) {
                    VStack(spacing: 0) {
                        Picker("View", selection: $mode) {
                            ForEach(Mode.allCases) { mode in
                                Text(mode.rawValue).tag(mode)
                            }
                        }
                        .pickerStyle(.segmented)
                        .padding(.horizontal)
                        .padding(.vertical, 6)
                        .accessibilityIdentifier("diaryMode")
                        if mode == .day {
                            DayNavigator(day: $day)
                        }
                    }
                    .background(.bar)
                }
                .sheet(item: $addingTo) { meal in
                    AddEntryView(profileID: profile.id, day: day, mealType: meal)
                }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch mode {
        case .day:
            DayEntriesList(profileID: profile.id, day: day, targets: profile.targets, waterGoalMl: profile.waterTrackingEnabled ? profile.waterGoalMl : nil) { meal in
                addingTo = meal
            }
        case .week, .month:
            HistoryView(
                profileID: profile.id,
                period: mode == .week ? .week : .month,
                targets: profile.targets,
                endDay: $historyEnd
            ) { selected in
                day = selected
                mode = .day
            }
            .id("\(mode.rawValue)-\(historyEnd.rawValue)")
        }
    }
}

/// Previous / next day and a date picker to jump to any day.
struct DayNavigator: View {
    @Binding var day: DayKey

    var body: some View {
        HStack {
            Button {
                day = day.adding(days: -1)
            } label: {
                Image(systemName: "chevron.left")
                    .padding(8)
            }
            .accessibilityLabel("Previous Day")
            .accessibilityIdentifier("previousDayButton")

            Spacer()
            DatePicker("Day", selection: dateBinding, displayedComponents: .date)
                .labelsHidden()
            if day != DayKey.today() {
                Button("Today") { day = DayKey.today() }
                    .font(.subheadline.weight(.semibold))
            }
            Spacer()

            Button {
                day = day.adding(days: 1)
            } label: {
                Image(systemName: "chevron.right")
                    .padding(8)
            }
            .accessibilityLabel("Next Day")
            .accessibilityIdentifier("nextDayButton")
        }
        .padding(.horizontal)
        .padding(.vertical, 6)
        .background(.bar)
    }

    private var dateBinding: Binding<Date> {
        Binding(
            get: { day.startDate() },
            set: { day = DayKey(date: $0) }
        )
    }
}

/// The entries of one day for one profile, grouped by meal, with totals.
struct DayEntriesList: View {
    let profileID: UUID
    let day: DayKey
    let targets: NutritionTargets
    /// Nil when water tracking is off.
    let waterGoalMl: Double?
    let onAdd: (MealType) -> Void

    @Environment(\.modelContext) private var context
    @Query private var entries: [DiaryEntry]
    @State private var editing: DiaryEntry?
    @State private var pendingDeletion: DiaryEntry?
    @State private var error: NutriFitError?

    init(profileID: UUID, day: DayKey, targets: NutritionTargets, waterGoalMl: Double? = nil, onAdd: @escaping (MealType) -> Void) {
        self.targets = targets
        self.waterGoalMl = waterGoalMl
        self.profileID = profileID
        self.day = day
        self.onAdd = onAdd
        let owner = profileID
        let dayValue = day.rawValue
        // Always filtered by the profile: another profile's entries never load here.
        _entries = Query(
            filter: #Predicate<DiaryEntry> { $0.profileID == owner && $0.dayValue == dayValue },
            sort: \DiaryEntry.createdAt
        )
    }

    var body: some View {
        let summary = DaySummary(lines: entries.map(\.line))
        List {
            Section {
                DaySummaryCard(summary: summary, targets: targets)
            }
            ForEach(MealType.allCases) { meal in
                Section {
                    ForEach(entries.filter { $0.mealType == meal }) { entry in
                        Button {
                            editing = entry
                        } label: {
                            DiaryEntryRow(entry: entry)
                        }
                        .swipeActions {
                            Button("Delete", systemImage: "trash", role: .destructive) {
                                pendingDeletion = entry
                            }
                        }
                    }
                    Button {
                        onAdd(meal)
                    } label: {
                        Label("Add to \(meal.displayName)", systemImage: "plus.circle")
                    }
                    .accessibilityIdentifier("add-\(meal.rawValue)")
                } header: {
                    HStack {
                        Text(meal.displayName)
                        Spacer()
                        Text(NutritionFormat.kcal(summary.total(for: meal).energyKcal))
                            .monospacedDigit()
                    }
                }
            }
            if let waterGoalMl {
                WaterSection(profileID: profileID, day: day, goalMl: waterGoalMl)
            }
        }
        .sheet(item: $editing) { entry in
            AmountView(editing: entry, profileID: profileID)
        }
        .confirmationDialog(
            "Delete Entry?",
            isPresented: isConfirmingDeletion,
            titleVisibility: .visible,
            presenting: pendingDeletion
        ) { entry in
            Button("Delete", role: .destructive) { delete(entry) }
            Button("Cancel", role: .cancel) {}
        } message: { entry in
            Text("“\(entry.name)” will be removed from this day.")
        }
        .errorAlert($error)
    }

    private var isConfirmingDeletion: Binding<Bool> {
        Binding(
            get: { pendingDeletion != nil },
            set: { if !$0 { pendingDeletion = nil } }
        )
    }

    private func delete(_ entry: DiaryEntry) {
        do {
            try DiaryStore(context: context, profileID: profileID).delete(entry)
        } catch {
            self.error = NutriFitError(error, operation: "delete the entry")
        }
    }
}
