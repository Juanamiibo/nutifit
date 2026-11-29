import SwiftUI

/// The four tracked nutrients with their presentation (colour, units, icons).
enum Nutrient: String, CaseIterable, Identifiable {
    case energy
    case protein
    case carbohydrates
    case fat

    var id: String { rawValue }

    var label: String {
        switch self {
        case .energy: return "Calories"
        case .protein: return "Protein"
        case .carbohydrates: return "Carbs"
        case .fat: return "Fat"
        }
    }

    var longLabel: String {
        switch self {
        case .energy: return "Calories"
        case .protein: return "Protein"
        case .carbohydrates: return "Carbohydrates"
        case .fat: return "Fat"
        }
    }

    var unit: String { self == .energy ? "kcal" : "g" }

    /// System colours adapt automatically to light and dark mode.
    var color: Color {
        switch self {
        case .energy: return .orange
        case .protein: return .blue
        case .carbohydrates: return .green
        case .fat: return .purple
        }
    }

    var systemImage: String {
        switch self {
        case .energy: return "flame.fill"
        case .protein: return "bolt.heart.fill"
        case .carbohydrates: return "leaf.fill"
        case .fat: return "drop.halffull"
        }
    }

    static var macros: [Nutrient] { [.protein, .carbohydrates, .fat] }

    func value(in macros: Macros) -> Double {
        switch self {
        case .energy: return macros.energyKcal
        case .protein: return macros.protein
        case .carbohydrates: return macros.carbohydrates
        case .fat: return macros.fat
        }
    }

    /// Display string with consistent rounding (kcal whole, grams one decimal).
    func format(_ value: Double, withUnit: Bool = true) -> String {
        let rounded = self == .energy ? NutritionRounding.kcal(value) : NutritionRounding.grams(value)
        let number = self == .energy
            ? rounded.formatted(.number.precision(.fractionLength(0)))
            : rounded.formatted(.number.precision(.fractionLength(0...1)))
        return withUnit ? "\(number) \(unit)" : number
    }
}

enum Theme {
    static let cornerRadius: CGFloat = 18
    static let spacing: CGFloat = 16
    static let water = Color.cyan
    static let cardBackground = Color(.secondarySystemGroupedBackground)
    static let screenBackground = Color(.systemGroupedBackground)
}

extension NutritionStatus {
    var color: Color {
        switch self {
        case .complete: return .green
        case .estimated: return .orange
        case .partial: return .red
        }
    }

    var systemImage: String {
        switch self {
        case .complete: return "checkmark.seal.fill"
        case .estimated: return "plusminus.circle.fill"
        case .partial: return "exclamationmark.triangle.fill"
        }
    }
}

enum Formatting {
    static func milliliters(_ value: Double) -> String {
        "\(NutritionRounding.milliliters(value).formatted(.number.precision(.fractionLength(0)))) ml"
    }

    static func minutes(_ value: Int?) -> String? {
        guard let value, value > 0 else { return nil }
        if value < 60 { return "\(value) min" }
        let hours = value / 60, minutes = value % 60
        return minutes == 0 ? "\(hours) h" : "\(hours) h \(minutes) min"
    }

    static func quantity(_ value: Double) -> String {
        NumberFormatting.quantity(value)
    }
}
