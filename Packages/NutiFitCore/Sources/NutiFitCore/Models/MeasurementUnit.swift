import Foundation

/// The physical dimension of a unit. Conversions are only allowed within a
/// dimension unless food-specific data (density or portion weight) is available.
public enum UnitDimension: String, Codable, Sendable {
    case mass
    case volume
    /// Pieces, slices, cloves… — require a food-specific weight.
    case count
}

/// Units NutiFit understands in recipes and the diary.
///
/// Raw values are stable identifiers stored in the database and in CloudKit;
/// never rename them.
public enum MeasurementUnit: String, Codable, Sendable, CaseIterable, Identifiable {
    // Mass
    case gram = "g"
    case kilogram = "kg"
    case milligram = "mg"
    case ounce = "oz"
    case pound = "lb"
    // Volume
    case milliliter = "ml"
    case centiliter = "cl"
    case deciliter = "dl"
    case liter = "l"
    case teaspoon = "tsp"
    case tablespoon = "tbsp"
    case cup = "cup"
    // Count
    case piece = "piece"
    case slice = "slice"
    case clove = "clove"
    case pinch = "pinch"
    case serving = "serving"

    public var id: String { rawValue }

    public var dimension: UnitDimension {
        switch self {
        case .gram, .kilogram, .milligram, .ounce, .pound:
            return .mass
        case .milliliter, .centiliter, .deciliter, .liter, .teaspoon, .tablespoon, .cup:
            return .volume
        case .piece, .slice, .clove, .pinch, .serving:
            return .count
        }
    }

    /// Factor to the dimension's base unit (grams for mass, millilitres for volume).
    /// `nil` for count units, which need food-specific data.
    public var baseFactor: Double? {
        switch self {
        case .gram: return 1
        case .kilogram: return 1000
        case .milligram: return 0.001
        case .ounce: return 28.349523125      // international avoirdupois ounce (exact)
        case .pound: return 453.59237         // international pound (exact)
        case .milliliter: return 1
        case .centiliter: return 10
        case .deciliter: return 100
        case .liter: return 1000
        case .teaspoon: return 5              // metric teaspoon
        case .tablespoon: return 15           // metric tablespoon
        case .cup: return 240                 // US legal cup; metric cup is 250 ml
        case .piece, .slice, .clove, .pinch, .serving: return nil
        }
    }

    /// Whether converting to the base unit is exact by definition.
    ///
    /// Cups are not: recipes use 236.6 ml (US customary), 240 ml (US legal) or 250 ml (metric).
    public var isExactConversion: Bool {
        switch self {
        case .cup: return false
        default: return baseFactor != nil
        }
    }

    public var symbol: String {
        switch self {
        case .gram, .kilogram, .milligram, .ounce, .pound,
             .milliliter, .centiliter, .deciliter, .liter,
             .teaspoon, .tablespoon:
            return rawValue
        case .cup: return "cup"
        case .piece: return "pc"
        case .slice: return "slice"
        case .clove: return "clove"
        case .pinch: return "pinch"
        case .serving: return "serving"
        }
    }

    public var displayName: String {
        switch self {
        case .gram: return "Grams (g)"
        case .kilogram: return "Kilograms (kg)"
        case .milligram: return "Milligrams (mg)"
        case .ounce: return "Ounces (oz)"
        case .pound: return "Pounds (lb)"
        case .milliliter: return "Millilitres (ml)"
        case .centiliter: return "Centilitres (cl)"
        case .deciliter: return "Decilitres (dl)"
        case .liter: return "Litres (l)"
        case .teaspoon: return "Teaspoons (5 ml)"
        case .tablespoon: return "Tablespoons (15 ml)"
        case .cup: return "Cups (≈240 ml)"
        case .piece: return "Pieces"
        case .slice: return "Slices"
        case .clove: return "Cloves"
        case .pinch: return "Pinches"
        case .serving: return "Servings"
        }
    }

    /// Text such as "150 g", "2 servings", "1 pc".
    public func format(_ quantity: Double) -> String {
        let number = NumberFormatting.quantity(quantity)
        switch self {
        case .serving:
            return "\(number) \(quantity == 1 ? "serving" : "servings")"
        case .slice, .clove, .pinch:
            return "\(number) \(quantity == 1 ? symbol : symbol + (self == .pinch ? "es" : "s"))"
        case .cup:
            return "\(number) \(quantity == 1 ? "cup" : "cups")"
        default:
            return "\(number) \(symbol)"
        }
    }

    /// Units offered in pickers, metric first.
    public static let pickerOrder: [MeasurementUnit] = [
        .gram, .kilogram, .milliliter, .liter, .teaspoon, .tablespoon, .cup,
        .piece, .slice, .clove, .pinch, .serving, .centiliter, .deciliter, .milligram, .ounce, .pound
    ]

    /// Recognises unit words in English and Spanish (recipes for this app are often Spanish).
    public static func parse(_ token: String) -> MeasurementUnit? {
        var key = token.trimmingCharacters(in: .whitespacesAndNewlines)
        // "T" and "t" are ambiguous shorthand (tablespoon vs teaspoon) — deliberately unsupported.
        key = key.lowercased()
        while key.hasSuffix(".") { key.removeLast() }
        key = key.folding(options: [.diacriticInsensitive], locale: nil)
        return aliases[key]
    }

    private static let aliases: [String: MeasurementUnit] = {
        var map: [String: MeasurementUnit] = [:]
        func add(_ unit: MeasurementUnit, _ words: [String]) {
            for word in words { map[word] = unit }
        }
        add(.gram, ["g", "gr", "grs", "gram", "grams", "gramme", "grammes", "gramo", "gramos"])
        add(.kilogram, ["kg", "kgs", "kilo", "kilos", "kilogram", "kilograms", "kilogramo", "kilogramos"])
        add(.milligram, ["mg", "milligram", "milligrams", "miligramo", "miligramos"])
        add(.ounce, ["oz", "ounce", "ounces", "onza", "onzas"])
        add(.pound, ["lb", "lbs", "pound", "pounds", "libra", "libras"])
        add(.milliliter, ["ml", "mls", "milliliter", "milliliters", "millilitre", "millilitres", "mililitro", "mililitros", "cc"])
        add(.centiliter, ["cl", "centiliter", "centiliters", "centilitre", "centilitres", "centilitro", "centilitros"])
        add(.deciliter, ["dl", "deciliter", "deciliters", "decilitre", "decilitres", "decilitro", "decilitros"])
        add(.liter, ["l", "lt", "lts", "liter", "liters", "litre", "litres", "litro", "litros"])
        add(.teaspoon, ["tsp", "tsps", "teaspoon", "teaspoons", "cucharadita", "cucharaditas", "cdta", "cdtas", "cdita", "cditas", "cuchara de postre"])
        add(.tablespoon, ["tbsp", "tbsps", "tbs", "tbl", "tablespoon", "tablespoons", "cucharada", "cucharadas", "cda", "cdas"])
        add(.cup, ["cup", "cups", "taza", "tazas", "vaso", "vasos"])
        add(.piece, ["piece", "pieces", "pc", "pcs", "unit", "units", "unidad", "unidades", "ud", "uds", "u", "pieza", "piezas"])
        add(.slice, ["slice", "slices", "rebanada", "rebanadas", "loncha", "lonchas", "rodaja", "rodajas"])
        add(.clove, ["clove", "cloves", "diente", "dientes"])
        add(.pinch, ["pinch", "pinches", "pizca", "pizcas", "pellizco"])
        add(.serving, ["serving", "servings", "portion", "portions", "racion", "raciones", "porcion", "porciones"])
        return map
    }()
}

/// Small helpers for consistent number formatting without depending on locale state.
public enum NumberFormatting {
    /// Formats a quantity with up to two decimals, trimming trailing zeros: 1, 1.5, 0.25.
    public static func quantity(_ value: Double) -> String {
        let rounded = NutritionRounding.round(value, decimals: 2)
        guard rounded.isFinite, abs(rounded) < 1e15 else { return String(format: "%.0f", rounded) }
        if rounded == rounded.rounded() {
            return String(Int(rounded))
        }
        var text = String(format: "%.2f", rounded)
        while text.hasSuffix("0") { text.removeLast() }
        if text.hasSuffix(".") { text.removeLast() }
        return text
    }
}
