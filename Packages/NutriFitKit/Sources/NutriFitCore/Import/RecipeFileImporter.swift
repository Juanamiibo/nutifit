import Foundation

/// A recipe file written by the NutriFit Recipe Builder (`tools/recipe-builder`):
/// one JSON file per recipe, in the `recipes` folder of a Recipe Builder folder.
/// The format is described in `tools/recipe-builder/FORMAT.md`.
public struct RecipeFile: Codable, Hashable, Sendable {
    public static let formatName = "nutrifit-recipe"
    public static let supportedFormatVersion = 1

    public struct Ingredient: Codable, Hashable, Sendable {
        /// The line as the user wrote it ("200 g de pollo").
        public var text: String?
        public var quantity: Double?
        /// Canonical unit symbol, the same as `IngredientLine.unit`.
        public var unit: String?
        public var name: String?
    }

    /// Each value is optional: unknown values are null, never guessed.
    public struct Nutrition: Codable, Hashable, Sendable {
        /// `NutritionBasis.rawValue`: "perServing" or "wholeRecipe".
        public var basis: String?
        public var kcal: Double?
        public var protein: Double?
        public var carbohydrates: Double?
        public var fat: Double?
    }

    public var format: String
    public var formatVersion: Int
    /// Sequential number given by the Recipe Builder (0001, 0002...).
    public var id: Int?
    /// Stable identifier; becomes the recipe's ID in NutriFit.
    public var uuid: String
    public var name: String
    public var summary: String?
    /// `MealType.rawValue` or nil.
    public var category: String?
    public var tags: [String]?
    public var sourceUrl: String?
    public var sourcePlatform: String?
    public var servings: Int?
    public var prepMinutes: Int?
    public var cookMinutes: Int?
    /// Total time when the source gives it (it may include resting time).
    public var totalMinutes: Int?
    public var ingredients: [Ingredient]?
    public var instructions: [String]?
    public var nutrition: Nutrition?
    public var thermomix: Bool?
    /// Path of the image relative to the Recipe Builder folder ("images/0001-pollo.jpg").
    public var image: String?
    /// True when `image` is only the placeholder (the recipe has no picture).
    public var imageIsPlaceholder: Bool?
    /// The text the recipe was structured from (kept for reference; not imported).
    public var sourceText: String?

    enum CodingKeys: String, CodingKey {
        case format, formatVersion, id, uuid, name, category, tags, sourceUrl, sourcePlatform, servings
        case prepMinutes, cookMinutes, totalMinutes, ingredients, instructions, nutrition, thermomix, image
        case imageIsPlaceholder, sourceText
        case summary = "description"
    }
}

/// A recipe file read and converted to a draft, ready for the user to review.
public struct ImportedRecipeFile: Hashable, Sendable {
    /// The recipe's ID in NutriFit: the file's `uuid`, so importing the same file
    /// again (on this iPhone or the other one) is recognised.
    public var id: UUID
    /// The Recipe Builder's number, for display.
    public var number: Int?
    /// Validated content, without the image (read separately from `imagePath`).
    public var draft: RecipeDraft
    /// Image path relative to the folder, or nil when the recipe has no picture.
    public var imagePath: String?
    /// What the user may want to complete after importing.
    public var missing: [String]
}

/// Converts Recipe Builder files into recipe drafts.
///
/// Mapping (nothing is invented; information without a field of its own goes to
/// the notes so it is not lost):
/// - category, and tags named like a meal ("Cena", "Dinner"...) → meal tags;
///   the other tags → notes.
/// - total time, or else preparation + cooking → the recipe's time (the separate
///   times are kept in the notes when there is more than one).
/// - Thermomix compatible → preparation method Thermomix.
/// - URL → source (platform in the notes); without a URL, the platform is the source.
/// - nutrition is used only when all four values are known; partial values go to
///   the notes and the recipe is marked as missing nutrition.
public enum RecipeFileImporter {
    private static let mealWords: [String: MealType] = [
        "breakfast": .breakfast, "desayuno": .breakfast, "desayunos": .breakfast,
        "lunch": .lunch, "comida": .lunch, "comidas": .lunch, "almuerzo": .lunch,
        "snack": .snack, "snacks": .snack, "merienda": .snack, "meriendas": .snack, "tentempie": .snack,
        "dinner": .dinner, "cena": .dinner, "cenas": .dinner
    ]

    public static func parse(_ data: Data) throws -> ImportedRecipeFile {
        let file: RecipeFile
        do {
            file = try JSONDecoder().decode(RecipeFile.self, from: data)
        } catch {
            throw NutriFitError.invalidInput(field: "Recipe file", reason: "This is not a NutriFit Recipe Builder file.")
        }
        guard file.format == RecipeFile.formatName else {
            throw NutriFitError.invalidInput(field: "Recipe file", reason: "This is not a NutriFit Recipe Builder file.")
        }
        guard file.formatVersion <= RecipeFile.supportedFormatVersion else {
            throw NutriFitError.invalidInput(field: "Recipe file", reason: "Made with a newer Recipe Builder. Update NutriFit.")
        }
        guard let id = UUID(uuidString: file.uuid) else {
            throw NutriFitError.invalidInput(field: "Recipe file", reason: "The recipe ID is missing or invalid.")
        }
        guard let servings = file.servings else {
            throw NutriFitError.invalidInput(field: "Servings", reason: "Missing in the file.")
        }

        var meals = Set<MealType>()
        if let category = file.category.flatMap(MealType.init(rawValue:)) {
            meals.insert(category)
        }
        var otherTags: [String] = []
        for tag in file.tags ?? [] {
            if let meal = mealWords[Validation.comparisonKey(tag)] {
                meals.insert(meal)
            } else if !tag.trimmingCharacters(in: .whitespaces).isEmpty {
                otherTags.append(tag)
            }
        }

        let ingredients = (file.ingredients ?? []).compactMap { item -> IngredientLine? in
            if let name = item.name?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty {
                return IngredientLine(quantity: item.quantity, unit: item.unit, name: name)
            }
            return item.text.flatMap(IngredientLineParser.parse)
        }
        let instructions = (file.instructions ?? [])
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        var notes: [String] = []
        var missing: [String] = []

        let url = file.sourceUrl?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let platform = file.sourcePlatform?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !url.isEmpty, !platform.isEmpty {
            notes.append("Platform: \(platform)")
        }
        if !otherTags.isEmpty {
            notes.append("Tags: \(otherTags.joined(separator: ", "))")
        }

        var minutes = file.totalMinutes
        if minutes == nil, file.prepMinutes != nil || file.cookMinutes != nil {
            minutes = (file.prepMinutes ?? 0) + (file.cookMinutes ?? 0)
        }
        let times = [("Preparation", file.prepMinutes), ("Cooking", file.cookMinutes), ("Total", file.totalMinutes)]
            .compactMap { label, value in value.map { "\(label) \($0) min" } }
        if times.count > 1 {
            notes.append(times.joined(separator: " · "))
        }

        var nutrition: RecipeNutrition?
        let basis = file.nutrition?.basis.flatMap(NutritionBasis.init(rawValue:)) ?? .perServing
        let values = file.nutrition
        if let kcal = values?.kcal, let protein = values?.protein, let carbs = values?.carbohydrates, let fat = values?.fat {
            nutrition = RecipeNutrition(
                values: Nutrients(energyKcal: kcal, protein: protein, carbohydrates: carbs, fat: fat),
                basis: basis
            )
        } else {
            let known = [
                values?.kcal.map { "\(IngredientLineParser.format($0)) kcal" },
                values?.protein.map { "protein \(IngredientLineParser.format($0)) g" },
                values?.carbohydrates.map { "carbohydrates \(IngredientLineParser.format($0)) g" },
                values?.fat.map { "fat \(IngredientLineParser.format($0)) g" }
            ].compactMap { $0 }
            if known.isEmpty {
                missing.append("Nutrition")
            } else {
                missing.append("Nutrition (only partly known)")
                let basisText = basis == .perServing ? "per serving" : "whole recipe"
                notes.append("Incomplete nutrition from the source (\(basisText)): \(known.joined(separator: " · "))")
            }
        }
        if ingredients.isEmpty { missing.append("Ingredients") }
        if instructions.isEmpty { missing.append("Instructions") }

        var imagePath: String?
        if file.imageIsPlaceholder != true, let image = file.image?.trimmingCharacters(in: .whitespaces), !image.isEmpty {
            // Only paths inside the folder.
            if image.hasPrefix("/") || image.split(separator: "/").contains("..") {
                missing.append("Image")
            } else {
                imagePath = image
            }
        }

        let draft = RecipeDraft(
            title: file.name,
            summary: file.summary ?? "",
            meals: meals,
            servings: servings,
            prepMinutes: minutes,
            prepMethod: file.thermomix == true ? .thermomix : nil,
            ingredients: ingredients,
            instructions: instructions.joined(separator: "\n"),
            nutrition: nutrition,
            source: url.isEmpty ? platform : url,
            notes: notes.joined(separator: "\n")
        )
        return ImportedRecipeFile(
            id: id,
            number: file.id,
            draft: try draft.validated(),
            imagePath: imagePath,
            missing: missing
        )
    }

    /// Recipe file names in a folder listing, sorted. Files iCloud Drive has not
    /// downloaded yet are listed as ".name.json.icloud"; they are included under
    /// their real name (reading them downloads them).
    public static func recipeFileNames(in names: [String]) -> [String] {
        let resolved = names.map { name -> String in
            if name.hasPrefix("."), name.hasSuffix(".icloud") {
                return String(name.dropFirst().dropLast(".icloud".count))
            }
            return name
        }
        return Set(resolved)
            .filter { $0.lowercased().hasSuffix(".json") && !$0.hasPrefix(".") && $0 != "index.json" }
            .sorted()
    }
}
