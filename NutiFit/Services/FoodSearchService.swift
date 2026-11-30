import Foundation
import SwiftData

/// HTTP client for Open Food Facts. Read-only, anonymous, rate-friendly.
struct OpenFoodFactsClient {
    var session: URLSession = .shared

    /// Open Food Facts asks API users to identify their app in the User-Agent.
    private static let userAgent = "NutiFit/1.0 (iOS; personal nutrition app)"

    /// Uses Open Food Facts' fast search service; if it fails or finds nothing,
    /// tries the classic search endpoint once.
    func search(_ query: String) async throws -> [FoodItem] {
        var firstError: Error?
        if let url = OpenFoodFacts.searchURL(query: query) {
            do {
                let foods = try OpenFoodFacts.parseSearch(try await get(url))
                if !foods.isEmpty { return foods }
            } catch {
                firstError = error
            }
        }
        guard let legacy = OpenFoodFacts.legacySearchURL(query: query) else { return [] }
        do {
            return try OpenFoodFacts.parseSearch(try await get(legacy))
        } catch {
            throw firstError ?? error
        }
    }

    func product(barcode: String) async throws -> FoodItem? {
        guard let url = OpenFoodFacts.productURL(barcode: barcode) else { return nil }
        return try OpenFoodFacts.parseProduct(try await get(url))
    }

    private func get(_ url: URL) async throws -> Data {
        var request = URLRequest(url: url, timeoutInterval: 10)
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw AppError.network("Unexpected response from Open Food Facts.") }
        guard (200..<300).contains(http.statusCode) else {
            throw AppError.network("Open Food Facts is unavailable right now (HTTP \(http.statusCode)). Try again later or use the local catalog.")
        }
        return data
    }
}

/// Food search across the offline catalog, the user's custom foods, cached
/// Open Food Facts products, and (on demand, when online) Open Food Facts.
@MainActor
struct FoodSearchService {
    var catalog: FoodCatalog = .bundled
    var client = OpenFoodFactsClient()

    struct LocalResults {
        var catalog: [FoodMatch]
        var custom: [FoodItem]
        var cached: [FoodItem]
        var resolution: FoodResolution
    }

    func localSearch(_ query: String, context: ModelContext) -> LocalResults {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalized = TextNormalizer.normalize(trimmed)

        let customFoods = ((try? context.fetch(FetchDescriptor<CustomFood>(sortBy: [SortDescriptor(\.name)]))) ?? [])
            .compactMap(\.food)
            .filter { normalized.isEmpty || TextNormalizer.normalize($0.name).contains(normalized) }

        var cached: [FoodItem] = []
        if !normalized.isEmpty {
            let descriptor = FetchDescriptor<CachedFood>(
                predicate: #Predicate { $0.searchText.contains(normalized) },
                sortBy: [SortDescriptor(\.name)]
            )
            cached = ((try? context.fetch(descriptor)) ?? []).prefix(30).compactMap(\.food)
        }

        return LocalResults(
            catalog: trimmed.isEmpty ? catalog.foods.map { FoodMatch(food: $0, score: 0, coversQuery: false, isExact: false) } : catalog.search(trimmed),
            custom: customFoods,
            cached: cached,
            resolution: trimmed.isEmpty ? .notFound : catalog.resolve(trimmed)
        )
    }

    /// Searches Open Food Facts and caches the results for offline use.
    func onlineSearch(_ query: String, context: ModelContext) async throws -> [FoodItem] {
        let foods = try await client.search(query)
        cache(foods, context: context)
        return foods
    }

    func cache(_ foods: [FoodItem], context: ModelContext) {
        for food in foods {
            let id = food.id
            var descriptor = FetchDescriptor<CachedFood>(predicate: #Predicate { $0.foodID == id })
            descriptor.fetchLimit = 1
            if let existing = try? context.fetch(descriptor).first {
                existing.update(food)
            } else {
                context.insert(CachedFood(food: food))
            }
        }
        try? context.save()
    }

    func saveCustomFood(_ food: FoodItem, context: ModelContext) throws {
        guard !food.name.trimmingCharacters(in: .whitespaces).isEmpty else { throw AppError.validation("Enter a name for the food.") }
        guard food.per100.isValid else { throw AppError.validation("Nutrition values must be zero or greater.") }
        context.insert(CustomFood(food: food))
        try context.save()
    }
}
