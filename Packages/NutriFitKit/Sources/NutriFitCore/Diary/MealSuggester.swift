import Foundation

/// A recipe that could be suggested, with the data the suggester needs.
public struct SuggestionCandidate: Hashable, Sendable, Identifiable {
    public var id: UUID
    public var title: String
    public var perServing: Nutrients
    public var mealType: MealType?
    public var category: RecipeCategory
    /// Disliked foods found in the recipe; such recipes are never suggested.
    public var dislikedMatches: [String]

    public init(id: UUID, title: String, perServing: Nutrients, mealType: MealType?, category: RecipeCategory, dislikedMatches: [String] = []) {
        self.id = id
        self.title = title
        self.perServing = perServing
        self.mealType = mealType
        self.category = category
        self.dislikedMatches = dislikedMatches
    }

    func suits(_ meal: MealType) -> Bool {
        if let mealType { return mealType == meal }
        switch (category, meal) {
        case (.breakfasts, .breakfast), (.meals, .lunch), (.dinners, .dinner): return true
        default: return false
        }
    }
}

/// A recipe and amount that fits what is left of today's targets for one meal.
public struct MealSuggestion: Hashable, Sendable, Identifiable {
    public var id: UUID
    public var title: String
    public var servings: Double
    public var nutrients: Nutrients
    /// 0...1: how closely the amount matches this meal's share of what is left.
    public var fit: Double

    public var fitLabel: String {
        fit >= 0.75 ? "Good fit" : "Close fit"
    }
}

/// Suggests library recipes for the meals not logged yet, so the day adds up to
/// the profile's own targets. It only ranks recipes against the user's numbers;
/// it never proposes lower targets or skipping meals.
public enum MealSuggester {
    /// Usual share of the day for each meal, used to split what is left.
    public static let mealShares: [MealType: Double] = [.breakfast: 0.25, .lunch: 0.35, .snack: 0.10, .dinner: 0.30]
    public static let servingOptions: [Double] = [0.5, 1, 1.5, 2]
    public static let minimumFit = 0.5

    /// Meals of the day that have no entries yet, in day order.
    public static func remainingMeals(logged: Set<MealType>) -> [MealType] {
        MealType.allCases.filter { !logged.contains($0) }
    }

    /// This meal's share of what is left of the targets. Nil without a calorie
    /// target or when the meal is not among the remaining ones.
    public static func budget(
        for meal: MealType,
        remainingMeals: [MealType],
        targets: NutritionTargets,
        consumed: Nutrients
    ) -> Nutrients? {
        guard remainingMeals.contains(meal), let remaining = targets.remaining(after: consumed) else { return nil }
        let totalShare = remainingMeals.compactMap { mealShares[$0] }.reduce(0, +)
        guard totalShare > 0 else { return nil }
        return remaining.scaled(by: (mealShares[meal] ?? 0) / totalShare)
    }

    /// Up to `limit` recipes whose amount best matches `budget`, best first.
    public static func suggestions(
        for meal: MealType,
        budget: Nutrients,
        targets: NutritionTargets,
        candidates: [SuggestionCandidate],
        limit: Int = 3
    ) -> [MealSuggestion] {
        guard budget.energyKcal >= 50 else { return [] }
        var best: [MealSuggestion] = []
        for candidate in candidates where candidate.dislikedMatches.isEmpty && candidate.perServing.energyKcal > 0 {
            var top: MealSuggestion?
            for servings in servingOptions {
                let nutrients = candidate.perServing.scaled(by: servings)
                var fit = 1 - error(of: nutrients, against: budget, targets: targets)
                fit -= abs(servings - 1) * 0.04          // prefer whole servings when similar
                if candidate.suits(meal) { fit += 0.08 }  // prefer recipes meant for this meal
                fit = min(max(fit, 0), 1)
                if fit > (top?.fit ?? -1) {
                    top = MealSuggestion(id: candidate.id, title: candidate.title, servings: servings, nutrients: nutrients, fit: fit)
                }
            }
            if let top, top.fit >= minimumFit {
                best.append(top)
            }
        }
        return Array(best.sorted { $0.fit != $1.fit ? $0.fit > $1.fit : $0.title < $1.title }.prefix(limit))
    }

    /// Weighted relative distance between an amount and the budget, over the
    /// components that have a target (calories weigh most).
    static func error(of nutrients: Nutrients, against budget: Nutrients, targets: NutritionTargets) -> Double {
        var parts: [(value: Double, weight: Double)] = []
        func add(_ actual: Double, _ wanted: Double, floor: Double, weight: Double) {
            parts.append((min(abs(actual - wanted) / max(wanted, floor), 1), weight))
        }
        add(nutrients.energyKcal, budget.energyKcal, floor: 100, weight: 2)
        if targets.protein != nil { add(nutrients.protein, budget.protein, floor: 10, weight: 1.5) }
        if targets.carbohydrates != nil { add(nutrients.carbohydrates, budget.carbohydrates, floor: 10, weight: 1) }
        if targets.fat != nil { add(nutrients.fat, budget.fat, floor: 10, weight: 1) }
        let weight = parts.map(\.weight).reduce(0, +)
        return parts.map { $0.value * $0.weight }.reduce(0, +) / weight
    }
}
