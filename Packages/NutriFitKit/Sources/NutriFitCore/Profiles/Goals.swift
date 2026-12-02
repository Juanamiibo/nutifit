import Foundation

/// The profile's general goal. It only labels the profile: NutriFit never derives
/// targets from it or recommends any intake.
public enum GoalType: String, CaseIterable, Codable, Sendable, Identifiable {
    case muscleGain
    case maintenance
    case weightLoss

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .muscleGain: "Muscle Gain"
        case .maintenance: "Maintenance"
        case .weightLoss: "Weight Loss"
        }
    }
}

/// Daily targets typed by the user. Each value is optional; nil = not set.
/// These are personal reference values, never calculated or recommended.
public struct NutritionTargets: Hashable, Sendable, Codable {
    public var energyKcal: Double?
    public var protein: Double?
    public var carbohydrates: Double?
    public var fat: Double?

    public init(energyKcal: Double? = nil, protein: Double? = nil, carbohydrates: Double? = nil, fat: Double? = nil) {
        self.energyKcal = energyKcal
        self.protein = protein
        self.carbohydrates = carbohydrates
        self.fat = fat
    }

    public static let none = NutritionTargets()

    public var isEmpty: Bool {
        energyKcal == nil && protein == nil && carbohydrates == nil && fat == nil
    }

    /// Checks that every value set is a positive, plausible number (it catches
    /// typing mistakes such as 25000 kcal; it does not judge the value).
    public func validated() throws -> NutritionTargets {
        try Self.check(energyKcal, field: "Calories", maximum: 10_000)
        try Self.check(protein, field: "Protein", maximum: 1_000)
        try Self.check(carbohydrates, field: "Carbohydrates", maximum: 1_000)
        try Self.check(fat, field: "Fat", maximum: 1_000)
        return self
    }

    private static func check(_ value: Double?, field: String, maximum: Double) throws {
        guard let value else { return }
        guard value.isFinite, value > 0, value <= maximum else {
            throw NutriFitError.invalidInput(field: field, reason: "Enter a value greater than 0 and at most \(Int(maximum)).")
        }
    }

    /// Target minus consumed, never below zero, for the components that are set.
    public func remaining(after consumed: Nutrients) -> Nutrients? {
        guard let energyKcal else { return nil }
        return Nutrients(
            energyKcal: max(energyKcal - consumed.energyKcal, 0),
            protein: max((protein ?? 0) - consumed.protein, 0),
            carbohydrates: max((carbohydrates ?? 0) - consumed.carbohydrates, 0),
            fat: max((fat ?? 0) - consumed.fat, 0)
        )
    }
}

/// Free-text food preferences and disliked foods of a profile.
public enum FoodPreferences {
    /// Items of a comma- or line-separated list, trimmed, without empty ones.
    public static func items(_ text: String) -> [String] {
        text.split(whereSeparator: { $0 == "," || $0.isNewline })
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    /// The disliked foods that appear in `texts` (ingredient names, food names...),
    /// ignoring case, accents and a plural "s"/"es".
    public static func matches(disliked: [String], in texts: [String]) -> [String] {
        let haystack = " " + texts.map(Validation.comparisonKey).joined(separator: " ") + " "
        return disliked.filter { item in
            let key = Validation.comparisonKey(item)
            guard !key.isEmpty else { return false }
            var stems = [key]
            if key.hasSuffix("es"), key.count > 4 { stems.append(String(key.dropLast(2))) }
            if key.hasSuffix("s"), key.count > 3 { stems.append(String(key.dropLast())) }
            return stems.contains { haystack.contains($0) }
        }
    }
}
