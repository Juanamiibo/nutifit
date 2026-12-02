#if canImport(SwiftData)
import Foundation
import NutriFitCore

/// Suggestions for one meal of the day.
public struct MealSuggestionGroup: Identifiable, Sendable {
    public var meal: MealType
    public var budget: Nutrients
    public var suggestions: [MealSuggestion]
    public var id: MealType { meal }
}

/// Builds today's recipe suggestions for a profile from its targets, what it has
/// logged and the shared library. Nil when the profile has no calorie target.
@MainActor
public enum MealSuggestionService {
    public static func groups(profile: Profile, entries: [DiaryEntry], recipes: [Recipe]) -> [MealSuggestionGroup]? {
        let targets = profile.targets
        guard targets.energyKcal != nil else { return nil }
        let consumed = entries.map(\.nutrients).total()
        let remaining = MealSuggester.remainingMeals(logged: Set(entries.map(\.mealType)))
        let disliked = profile.dislikedList
        let candidates = recipes.compactMap { $0.suggestionCandidate(disliked: disliked) }
        return remaining.compactMap { meal in
            guard let budget = MealSuggester.budget(for: meal, remainingMeals: remaining, targets: targets, consumed: consumed) else {
                return nil
            }
            return MealSuggestionGroup(
                meal: meal,
                budget: budget,
                suggestions: MealSuggester.suggestions(for: meal, budget: budget, targets: targets, candidates: candidates)
            )
        }
    }
}
#endif
