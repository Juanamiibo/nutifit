import Foundation

/// Request building and response parsing for the Open Food Facts search API.
/// The network call itself lives in the app; this part is pure and testable.
public enum OpenFoodFacts {
    /// Identifies the app to Open Food Facts, as their API terms ask. No personal data.
    public static let userAgent = "NutriFit/0.3 (personal iOS app)"

    public static func searchURL(for query: String, pageSize: Int = 20) -> URL? {
        var components = URLComponents(string: "https://world.openfoodfacts.org/cgi/search.pl")
        components?.queryItems = [
            URLQueryItem(name: "search_terms", value: query),
            URLQueryItem(name: "search_simple", value: "1"),
            URLQueryItem(name: "action", value: "process"),
            URLQueryItem(name: "json", value: "1"),
            URLQueryItem(name: "page_size", value: String(pageSize)),
            URLQueryItem(name: "fields", value: "code,product_name,brands,nutriments,nutrition_data_per")
        ]
        return components?.url
    }

    /// Products that have a name and all four values. Others are skipped rather
    /// than shown with invented or missing numbers.
    public static func parseSearchResponse(_ data: Data) throws -> [Food] {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let products = root["products"] as? [[String: Any]] else {
            throw NutriFitError.network(service: "Open Food Facts", details: "Unexpected response.")
        }
        return products.compactMap(food(from:))
    }

    static func food(from product: [String: Any]) -> Food? {
        guard let code = product["code"] as? String, !code.isEmpty,
              let rawName = product["product_name"] as? String,
              let nutriments = product["nutriments"] as? [String: Any] else {
            return nil
        }
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else {
            return nil
        }

        let kcal: Double?
        if let value = number(nutriments["energy-kcal_100g"]) {
            kcal = value
        } else if let kilojoules = number(nutriments["energy-kj_100g"]) ?? number(nutriments["energy_100g"]) {
            kcal = kilojoules / 4.184
        } else {
            kcal = nil
        }
        guard let kcal,
              let protein = number(nutriments["proteins_100g"]),
              let carbohydrates = number(nutriments["carbohydrates_100g"]),
              let fat = number(nutriments["fat_100g"]) else {
            return nil
        }
        let values = Nutrients(energyKcal: kcal, protein: protein, carbohydrates: carbohydrates, fat: fat)
        guard values.isValid else {
            return nil
        }

        let brand = (product["brands"] as? String)?
            .split(separator: ",").first
            .map { $0.trimmingCharacters(in: .whitespaces) }
        let displayName = brand.map { $0.isEmpty ? name : "\(name) (\($0))" } ?? name
        let per = (product["nutrition_data_per"] as? String)?.lowercased()

        return Food(
            id: "off:\(code)",
            name: displayName,
            state: .unspecified,
            basis: per == "100ml" ? .per100ml : .per100g,
            per100: values,
            source: .openFoodFacts,
            reference: "Open Food Facts product \(code) (community data)"
        )
    }

    /// Open Food Facts sends numbers either as JSON numbers or as strings.
    static func number(_ value: Any?) -> Double? {
        switch value {
        case let number as Double: number.isFinite ? number : nil
        case let number as Int: Double(number)
        case let text as String: Double(text.replacingOccurrences(of: ",", with: "."))
        default: nil
        }
    }
}
