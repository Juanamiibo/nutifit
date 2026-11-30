import Foundation

/// Open Food Facts (https://world.openfoodfacts.org) request building and response parsing.
///
/// Networking lives in the app target; this type is pure so it can be tested offline.
/// Products are only accepted when energy, protein, carbohydrates and fat per 100 g/ml
/// are all present — NutiFit never fills in missing values.
public enum OpenFoodFacts {

    public static let fields = "code,product_name,product_name_en,product_name_es,generic_name,brands,nutriments,serving_quantity,serving_quantity_unit,product_quantity_unit,quantity,nutrition_data_per"

    /// Primary search: Open Food Facts' search service ("search-a-licious"). Fast and
    /// meant for full-text queries. Returns `{"hits": [...]}`.
    public static func searchURL(query: String, pageSize: Int = 20) -> URL? {
        var components = URLComponents(string: "https://search.openfoodfacts.org/search")
        components?.queryItems = [
            URLQueryItem(name: "q", value: query),
            URLQueryItem(name: "page_size", value: String(pageSize)),
            URLQueryItem(name: "langs", value: "es,en"),
            URLQueryItem(name: "fields", value: fields)
        ]
        return components?.url
    }

    /// Fallback: the classic search endpoint (slower, rate limited). Returns `{"products": [...]}`.
    public static func legacySearchURL(query: String, pageSize: Int = 20) -> URL? {
        var components = URLComponents(string: "https://world.openfoodfacts.org/cgi/search.pl")
        components?.queryItems = [
            URLQueryItem(name: "search_terms", value: query),
            URLQueryItem(name: "search_simple", value: "1"),
            URLQueryItem(name: "action", value: "process"),
            URLQueryItem(name: "json", value: "1"),
            URLQueryItem(name: "page_size", value: String(pageSize)),
            URLQueryItem(name: "fields", value: fields)
        ]
        return components?.url
    }

    public static func productURL(barcode: String) -> URL? {
        let digits = barcode.filter(\.isNumber)
        guard !digits.isEmpty else { return nil }
        return URL(string: "https://world.openfoodfacts.org/api/v2/product/\(digits).json?fields=\(fields)")
    }

    public enum ParseError: Error, Equatable {
        case invalidJSON
    }

    public static func parseSearch(_ data: Data, retrievedAt: Date = Date()) throws -> [FoodItem] {
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw ParseError.invalidJSON }
        // Legacy search returns "products"; the search service returns "hits".
        let products = (json["products"] ?? json["hits"]) as? [[String: Any]] ?? []
        return products.compactMap { food(from: $0, retrievedAt: retrievedAt) }
    }

    public static func parseProduct(_ data: Data, retrievedAt: Date = Date()) throws -> FoodItem? {
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw ParseError.invalidJSON }
        guard let product = json["product"] as? [String: Any] else { return nil }
        return food(from: product, retrievedAt: retrievedAt)
    }

    static func food(from product: [String: Any], retrievedAt: Date) -> FoodItem? {
        guard let code = string(product["code"]), !code.isEmpty,
              let nutriments = product["nutriments"] as? [String: Any] else { return nil }
        let name = [product["product_name"], product["product_name_en"], product["product_name_es"], product["generic_name"]]
            .compactMap(string)
            .first { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        guard let name else { return nil }

        let energy: Double?
        if let kcal = number(nutriments["energy-kcal_100g"]) {
            energy = kcal
        } else if let kilojoules = number(nutriments["energy-kj_100g"]) ?? number(nutriments["energy_100g"]) {
            energy = kilojoules / 4.184   // exact by definition of the thermochemical calorie
        } else {
            energy = nil
        }
        guard let energy,
              let protein = number(nutriments["proteins_100g"]),
              let carbohydrates = number(nutriments["carbohydrates_100g"]),
              let fat = number(nutriments["fat_100g"]) else { return nil }
        let macros = Macros(energyKcal: energy, protein: protein, carbohydrates: carbohydrates, fat: fat)
        guard macros.isValid else { return nil }

        // OFF's *_100g values are per 100 ml for liquids.
        let quantityUnit = (string(product["product_quantity_unit"]) ?? "").lowercased()
        let per = (string(product["nutrition_data_per"]) ?? "").lowercased()
        let basis: NutritionBasis = ["ml", "cl", "l", "dl"].contains(quantityUnit) || per.contains("ml") ? .per100ml : .per100g

        var servingSize: Double?
        if let serving = number(product["serving_quantity"]), serving > 0 {
            let servingUnit = (string(product["serving_quantity_unit"]) ?? basis.baseUnit.rawValue).lowercased()
            if (basis == .per100g && servingUnit == "g") || (basis == .per100ml && servingUnit == "ml") {
                servingSize = serving
            }
        }

        let brand = string(product["brands"])?.components(separatedBy: ",").first?.trimmingCharacters(in: .whitespaces)
        return FoodItem(
            id: "off:\(code)",
            name: name.trimmingCharacters(in: .whitespaces),
            brand: brand?.isEmpty == true ? nil : brand,
            state: .notApplicable,
            category: "Packaged",
            basis: basis,
            per100: macros,
            servingSize: servingSize,
            source: NutritionSource(kind: .openFoodFacts, reference: code, detail: "Open Food Facts product \(code)", retrievedAt: retrievedAt)
        )
    }

    private static func string(_ value: Any?) -> String? {
        if let text = value as? String { return text }
        if let array = value as? [Any] { return array.lazy.compactMap { $0 as? String }.first }   // search service: brands is an array
        if let number = value as? NSNumber { return number.stringValue }
        return nil
    }

    private static func number(_ value: Any?) -> Double? {
        if let number = value as? NSNumber { return number.doubleValue }
        if let text = value as? String { return Double(text.replacingOccurrences(of: ",", with: ".")) }
        return nil
    }
}
