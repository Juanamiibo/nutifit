import SwiftUI
import SwiftData
import NutriFitCore
import NutriFitData

/// Today at a glance: progress towards the profile's targets and the next meal to
/// log (by time of day) with its add button and recipe ideas. The meals of the day
/// are in the Diary tab.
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
        let proposal = MealSuggestionService.nextMeal(profile: profile, entries: entries, recipes: recipes, at: AppClock.now())
        List {
            Section {
                DaySummaryCard(summary: summary, targets: profile.targets)
            }
            nextMealSection(proposal)
            if profile.waterTrackingEnabled {
                WaterSection(profileID: profile.id, day: DayKey.today(), goalMl: profile.waterGoalMl)
            }
        }
    }

    /// Logging in any other meal (the meals of the day are in the Diary tab).
    private func otherMealMenu(except meal: MealType?) -> some View {
        Menu {
            ForEach(MealType.allCases.filter { $0 != meal }) { other in
                Button(other.displayName) { onAdd(other) }
            }
        } label: {
            Label(meal == nil ? "Add Food" : "Add to Another Meal", systemImage: meal == nil ? "plus.circle.fill" : "plus.circle")
        }
        .accessibilityIdentifier("addOtherMealMenu")
    }

    /// The next meal not logged yet: a quick add button and, with targets, recipe ideas.
    @ViewBuilder
    private func nextMealSection(_ proposal: NextMealProposal?) -> some View {
        if let proposal {
            Section {
                Button {
                    onAdd(proposal.meal)
                } label: {
                    Label("Add \(proposal.meal.displayName)", systemImage: "plus.circle.fill")
                        .font(.headline)
                }
                .accessibilityIdentifier("addNextMealButton")
                otherMealMenu(except: proposal.meal)
                if proposal.budget == nil {
                    Text("Set your daily targets in Profile to get recipe ideas for this meal.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                } else if proposal.suggestions.isEmpty {
                    Text("No recipe in the library fits what is left for this meal.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                ForEach(proposal.suggestions) { suggestion in
                    Button {
                        log(suggestion, for: proposal.meal)
                    } label: {
                        SuggestionRow(suggestion: suggestion)
                    }
                    .accessibilityIdentifier("suggestion-\(proposal.meal.rawValue)")
                }
            } header: {
                Text("Next: \(proposal.meal.displayName)")
            } footer: {
                if let budget = proposal.budget {
                    Text("About \(NutritionFormat.kcal(budget.energyKcal)) fits what is left of your targets.")
                }
            }
        } else {
            Section {
                Label("All meals are logged for today.", systemImage: "checkmark.circle")
                    .foregroundStyle(.secondary)
                otherMealMenu(except: nil)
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
