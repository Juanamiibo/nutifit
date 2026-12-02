import SwiftUI
import SwiftData
import NutriFitCore
import NutriFitData

/// Today at a glance: calories, macronutrients and the four meals, with quick add.
/// (Goals and progress are added with the profile goals.)
struct HomeView: View {
    let profile: Profile
    @State private var addingTo: MealType?

    var body: some View {
        NavigationStack {
            TodayOverview(profileID: profile.id) { meal in
                addingTo = meal
            }
            .navigationTitle("Hi, \(profile.name)")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        addingTo = MealType.suggested(at: Date())
                    } label: {
                        Label("Add Food", systemImage: "plus")
                    }
                    .accessibilityIdentifier("homeAddButton")
                }
            }
            .sheet(item: $addingTo) { meal in
                AddEntryView(profileID: profile.id, day: DayKey.today(), mealType: meal)
            }
        }
    }
}

private struct TodayOverview: View {
    let onAdd: (MealType) -> Void
    @Query private var entries: [DiaryEntry]

    init(profileID: UUID, onAdd: @escaping (MealType) -> Void) {
        self.onAdd = onAdd
        let owner = profileID
        let today = DayKey.today().rawValue
        _entries = Query(
            filter: #Predicate<DiaryEntry> { $0.profileID == owner && $0.dayValue == today },
            sort: \DiaryEntry.createdAt
        )
    }

    var body: some View {
        let summary = DaySummary(lines: entries.map(\.line))
        List {
            Section {
                DaySummaryCard(summary: summary)
            }
            Section("Meals") {
                ForEach(MealType.allCases) { meal in
                    let mealEntries = entries.filter { $0.mealType == meal }
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(meal.displayName).font(.headline)
                            Text(mealEntries.isEmpty ? "Nothing logged" : mealEntries.map(\.name).joined(separator: ", "))
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Spacer()
                        if !mealEntries.isEmpty {
                            Text(NutritionFormat.kcal(summary.total(for: meal).energyKcal))
                                .monospacedDigit()
                        }
                        Button {
                            onAdd(meal)
                        } label: {
                            Image(systemName: "plus.circle.fill")
                                .font(.title2)
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("Add to \(meal.displayName)")
                    }
                }
            }
        }
    }
}
