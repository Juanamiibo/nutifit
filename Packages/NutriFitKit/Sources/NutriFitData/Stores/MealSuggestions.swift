#if canImport(SwiftData)
import Foundation
import NutriFitCore

/// What Home proposes now: the next meal not logged yet (by time of day and the
/// profile's meal times) and, when targets are set, recipes that fit it.
public struct NextMealProposal: Sendable {
    public var meal: MealType
    /// This meal's share of what is left of the targets; nil without a calorie target.
    public var budget: Nutrients?
    public var suggestions: [MealSuggestion]
}

@MainActor
public enum MealSuggestionService {
    /// Nil when every meal of the day is already logged.
    public static func nextMeal(
        profile: Profile,
        entries: [DiaryEntry],
        recipes: [Recipe],
        at date: Date = Date()
    ) -> NextMealProposal? {
        let schedule = profile.notificationSettings.schedule
        let logged = Set(entries.map(\.mealType))
        guard let meal = schedule.upcomingMeal(at: date, logged: logged) else { return nil }
        let targets = profile.targets
        let remaining = MealSuggester.remainingMeals(logged: logged)
        let consumed = entries.map(\.nutrients).total()
        guard let budget = MealSuggester.budget(for: meal, remainingMeals: remaining, targets: targets, consumed: consumed) else {
            return NextMealProposal(meal: meal, budget: nil, suggestions: [])
        }
        let disliked = profile.dislikedList
        let candidates = recipes.compactMap { $0.suggestionCandidate(disliked: disliked) }
        return NextMealProposal(
            meal: meal,
            budget: budget,
            suggestions: MealSuggester.suggestions(for: meal, budget: budget, targets: targets, candidates: candidates)
        )
    }
}
#endif
