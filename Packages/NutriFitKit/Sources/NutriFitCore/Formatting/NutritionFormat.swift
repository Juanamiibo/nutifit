import Foundation

/// Presentation of nutrition values. Rounding happens **only** here, never in
/// stored or summed values: calories as whole numbers, grams with one decimal.
public enum NutritionFormat {
    public static func roundedKcal(_ kcal: Double) -> Int {
        Int(kcal.rounded(.toNearestOrAwayFromZero))
    }

    public static func roundedGrams(_ grams: Double) -> Double {
        (grams * 10).rounded(.toNearestOrAwayFromZero) / 10
    }

    /// "1,250 kcal" (grouping follows the locale).
    public static func kcal(_ kcal: Double, locale: Locale = .current) -> String {
        "\(roundedKcal(kcal).formatted(.number.locale(locale))) kcal"
    }

    /// "12.5 g" (decimal separator follows the locale).
    public static func grams(_ grams: Double, locale: Locale = .current) -> String {
        "\(roundedGrams(grams).formatted(.number.precision(.fractionLength(1)).locale(locale))) g"
    }

    /// "430 kcal · P 32.0 g · C 40.0 g · F 12.0 g"
    public static func summary(_ nutrients: Nutrients, locale: Locale = .current) -> String {
        [
            kcal(nutrients.energyKcal, locale: locale),
            "P \(grams(nutrients.protein, locale: locale))",
            "C \(grams(nutrients.carbohydrates, locale: locale))",
            "F \(grams(nutrients.fat, locale: locale))"
        ].joined(separator: " · ")
    }
}
