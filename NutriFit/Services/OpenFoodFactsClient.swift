import Foundation
import NutriFitCore

/// Optional online search in Open Food Facts. Only called when the user asks for it.
enum OpenFoodFactsClient {
    static func search(_ query: String) async throws -> [Food] {
        let service = "Open Food Facts"
        guard let url = OpenFoodFacts.searchURL(for: query) else {
            throw NutriFitError.network(service: service, details: "Invalid search.")
        }
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.setValue(OpenFoodFacts.userAgent, forHTTPHeaderField: "User-Agent")
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            if let http = response as? HTTPURLResponse, http.statusCode != 200 {
                throw NutriFitError.network(service: service, details: "HTTP \(http.statusCode)")
            }
            return try OpenFoodFacts.parseSearchResponse(data)
        } catch let error as NutriFitError {
            throw error
        } catch {
            throw NutriFitError.network(service: service, details: error.localizedDescription)
        }
    }
}
