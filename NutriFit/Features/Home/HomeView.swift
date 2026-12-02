import SwiftUI
import SwiftData
import NutriFitCore
import NutriFitData

/// Today at a glance: progress towards the profile's targets, the four meals with
/// quick add, and recipe suggestions for the meals not logged yet.
struct HomeView: View {
    let profile: Profile
    @State private var addingTo: MealType?
    @State private var suggested: SuggestedLog?

    /// A suggestion the user chose to log: opens the amount screen prefilled.
    struct SuggestedLog: Identifiable {
        let id = UUID()
        let target: LogTarget
        let meal: MealType
        let servings: Double
    }

    var body: some View {
        NavigationStack {
            TodayOverview(
                profile: profile,
                onAdd: { addingTo = $0 },
                onSuggestion: { suggested = $0 }
            )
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
            .sheet(item: $suggested) { log in
                NavigationStack {
                    AmountView(target: log.target, profileID: profile.id, day: DayKey.today(), mealType: log.meal, quantity: log.servings) {
                        suggested = nil
                    }
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Cancel") { suggested = nil }
                        }
                    }
                }
            }
        }
    }
}

private struct TodayOverview: View {
    let profile: Profile
    let onAdd: (MealType) -> Void
    let onSuggestion: (HomeView.SuggestedLog) -> Void
    @Query private var entries: [DiaryEntry]
    @Query private var recipes: [Recipe]

    init(profile: Profile, onAdd: @escaping (MealType) -> Void, onSuggestion: @escaping (HomeView.SuggestedLog) -> Void) {
        self.profile = profile
        self.onAdd = onAdd
        self.onSuggestion = onSuggestion
        let owner = profile.id
        let today = DayKey.today().rawValue
        _entries = Query(
            filter: #Predicate<DiaryEntry> { $0.profileID == owner && $0.dayValue == today },
            sort: \DiaryEntry.createdAt
        )
    }

    var body: some View {
        let summary = DaySummary(lines: entries.map(\.line))
        let groups = MealSuggestionService.groups(profile: profile, entries: entries, recipes: recipes)
        List {
            Section {
                DaySummaryCard(summary: summary, targets: profile.targets)
            }
            Section("Meals") {
                ForEach(MealType.allCases) { meal in
                    mealRow(meal, entries: entries.filter { $0.mealType == meal }, summary: summary)
                }
            }
            suggestionsSection(groups)
        }
    }

    private func mealRow(_ meal: MealType, entries: [DiaryEntry], summary: DaySummary) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(meal.displayName).font(.headline)
                Text(entries.isEmpty ? "Nothing logged" : entries.map(\.name).joined(separator: ", "))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            if !entries.isEmpty {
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

    @ViewBuilder
    private func suggestionsSection(_ groups: [MealSuggestionGroup]?) -> some View {
        if let groups {
            ForEach(groups) { group in
                Section {
                    if group.suggestions.isEmpty {
                        Text("No recipe in the library fits what is left for this meal.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    ForEach(group.suggestions) { suggestion in
                        Button {
                            log(suggestion, for: group.meal)
                        } label: {
                            SuggestionRow(suggestion: suggestion)
                        }
                        .accessibilityIdentifier("suggestion-\(group.meal.rawValue)")
                    }
                } header: {
                    Text("Ideas for \(group.meal.displayName)")
                } footer: {
                    Text("About \(NutritionFormat.kcal(group.budget.energyKcal)) fits what is left of your targets.")
                }
            }
        } else {
            Section {
                Text("Set your daily targets in Profile to get recipe ideas for the rest of the day.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func log(_ suggestion: MealSuggestion, for meal: MealType) {
        guard let recipe = recipes.first(where: { $0.id == suggestion.id }),
              let perServing = recipe.facts.nutritionPerServing else { return }
        let target = LogTarget(
            name: recipe.title,
            source: .recipe(id: recipe.id, title: recipe.title, perServing: perServing, status: recipe.appliedCalculationStatus)
        )
        onSuggestion(HomeView.SuggestedLog(target: target, meal: meal, servings: suggestion.servings))
    }
}

private struct SuggestionRow: View {
    let suggestion: MealSuggestion

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(suggestion.title).foregroundStyle(.primary)
                Text("\(DiaryLogging.amountText(quantity: suggestion.servings, unit: DiaryUnit.serving)) · \(NutritionFormat.summary(suggestion.nutrients))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Text(suggestion.fitLabel)
                .font(.caption.weight(.semibold))
                .foregroundStyle(suggestion.fit >= 0.75 ? Color.green : Color.secondary)
        }
    }
}
