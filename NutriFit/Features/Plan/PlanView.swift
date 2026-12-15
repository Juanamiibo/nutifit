import SwiftUI
import SwiftData
import NutriFitCore
import NutriFitData

/// The meal plan of one week and the shopping list it needs.
struct PlanView: View {
    enum Mode: String, CaseIterable, Identifiable {
        case week = "Week"
        case shopping = "Shopping List"
        var id: String { rawValue }
    }

    let profile: Profile
    @State private var mode: Mode = .week
    @State private var week = PlanWeek(containing: DayKey.today())

    var body: some View {
        NavigationStack {
            Group {
                switch mode {
                case .week: WeekPlanList(profileID: profile.id, week: week)
                case .shopping: ShoppingListView(profileID: profile.id, week: week)
                }
            }
            // The queries of both screens depend on the week.
            .id(week)
            .navigationTitle("Plan")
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
                    .accessibilityIdentifier("planMode")
                    WeekNavigator(week: $week)
                }
                .background(.bar)
            }
        }
    }
}

/// Previous / next week, and back to the current one.
private struct WeekNavigator: View {
    @Binding var week: PlanWeek

    var body: some View {
        let current = PlanWeek(containing: DayKey.today())
        HStack {
            Button {
                week = week.previous
            } label: {
                Image(systemName: "chevron.left").padding(8)
            }
            .accessibilityLabel("Previous Week")
            .accessibilityIdentifier("previousWeekButton")
            Spacer()
            Text(week.displayText)
                .font(.subheadline.weight(.semibold))
            if week != current {
                Button("This Week") { week = current }
                    .font(.subheadline)
            }
            Spacer()
            Button {
                week = week.next
            } label: {
                Image(systemName: "chevron.right").padding(8)
            }
            .accessibilityLabel("Next Week")
            .accessibilityIdentifier("nextWeekButton")
        }
        .padding(.horizontal)
        .padding(.vertical, 6)
    }
}

extension PlanWeek {
    /// "14 Dec – 20 Dec"
    var displayText: String {
        let style = Date.FormatStyle.dateTime.day().month(.abbreviated)
        return "\(start.startDate().formatted(style)) – \(end.startDate().formatted(style))"
    }
}

/// The seven days of the week with their planned recipes.
private struct WeekPlanList: View {
    let profileID: UUID
    let week: PlanWeek

    @Environment(\.modelContext) private var context
    @Query private var meals: [PlannedMeal]
    @Query private var recipes: [Recipe]
    @State private var adding: AddTarget?
    @State private var editing: PlannedMeal?
    @State private var error: NutriFitError?

    struct AddTarget: Identifiable {
        let day: DayKey
        var id: Int { day.rawValue }
    }

    init(profileID: UUID, week: PlanWeek) {
        self.profileID = profileID
        self.week = week
        _meals = Query(filter: PlannedMeal.inWeek(week, of: profileID))
    }

    var body: some View {
        let available = Set(recipes.map(\.id))
        List {
            ForEach(Array(week.days.enumerated()), id: \.element) { index, day in
                Section {
                    ForEach(meals.filter { $0.dayValue == day.rawValue }.inPlanOrder()) { meal in
                        Button {
                            editing = meal
                        } label: {
                            PlannedMealRow(meal: meal, recipeExists: available.contains(meal.recipeID))
                        }
                        .swipeActions {
                            Button("Delete", systemImage: "trash", role: .destructive) { delete(meal) }
                        }
                    }
                    Button {
                        adding = AddTarget(day: day)
                    } label: {
                        Label("Plan a Recipe", systemImage: "plus.circle")
                    }
                    .accessibilityIdentifier("plan-add-\(index)")
                } header: {
                    HStack {
                        Text(day.startDate().formatted(.dateTime.weekday(.wide).day().month(.abbreviated)))
                        if day == DayKey.today() {
                            Text("Today").foregroundStyle(.tint)
                        }
                    }
                }
            }
        }
        .sheet(item: $adding) { target in
            PlanRecipePicker(profileID: profileID, day: target.day)
        }
        .sheet(item: $editing) { meal in
            NavigationStack {
                PlannedMealForm(profileID: profileID, mode: .edit(meal)) { editing = nil }
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Cancel") { editing = nil }
                        }
                    }
            }
        }
        .errorAlert($error)
    }

    private func delete(_ meal: PlannedMeal) {
        do {
            try PlanStore(context: context, profileID: profileID).delete(meal)
        } catch {
            self.error = NutriFitError(error, operation: "change the plan")
        }
    }
}

extension PlannedMeal {
    /// Always filtered by the profile, like the diary.
    static func inWeek(_ week: PlanWeek, of profileID: UUID) -> Predicate<PlannedMeal> {
        let first = week.start.rawValue
        let last = week.end.rawValue
        return #Predicate<PlannedMeal> { $0.profileID == profileID && $0.dayValue >= first && $0.dayValue <= last }
    }
}

private struct PlannedMealRow: View {
    let meal: PlannedMeal
    let recipeExists: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(meal.recipeTitle).foregroundStyle(Color.primary)
            Text("\(meal.mealType.displayName) · \(PlanRules.servingsText(meal.servings))")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            if !recipeExists {
                Text("This recipe is no longer in the library.")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
        }
    }
}
