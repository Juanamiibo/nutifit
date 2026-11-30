import XCTest
@testable import NutiFitCore

final class DuplicateDetectorTests: XCTestCase {

    private let library = [
        RecipeFingerprint(id: UUID(), title: "Easy Banana Oat Pancakes", ingredientNames: ["Bananas", "Rolled oats", "Eggs", "Milk"], sourceURL: nil),
        RecipeFingerprint(id: UUID(), title: "Lemon Chicken Traybake", ingredientNames: ["Chicken thighs", "Potatoes", "Lemon"], sourceURL: "https://www.example.com/recipes/lemon-chicken"),
        RecipeFingerprint(id: UUID(), title: "Lentil Soup", ingredientNames: ["Lentils", "Onion", "Carrot"], sourceURL: nil)
    ]

    func testSameSourceURLIsDuplicateEvenWithDifferentTitle() {
        let draft = RecipeFingerprint(id: UUID(), title: "Sunday traybake", ingredientNames: [], sourceURL: "http://example.com/recipes/lemon-chicken/?utm_source=ig")
        let candidates = DuplicateDetector.candidates(for: draft, in: library)
        XCTAssertEqual(candidates.first?.title, "Lemon Chicken Traybake")
        XCTAssertEqual(candidates.first?.reasons, [.sameSource])
    }

    func testSimilarTitleAndIngredients() {
        let draft = RecipeFingerprint(id: UUID(), title: "Banana oat pancakes", ingredientNames: ["banana", "oats", "egg", "milk"], sourceURL: nil)
        let candidates = DuplicateDetector.candidates(for: draft, in: library)
        XCTAssertEqual(candidates.count, 1)
        XCTAssertEqual(candidates.first?.title, "Easy Banana Oat Pancakes")
        XCTAssertTrue(candidates.first?.reasons.contains(.similarTitle) ?? false)
    }

    func testDifferentRecipeIsNotFlagged() {
        let draft = RecipeFingerprint(id: UUID(), title: "Chocolate Brownies", ingredientNames: ["Dark chocolate", "Butter", "Sugar", "Flour"], sourceURL: nil)
        XCTAssertTrue(DuplicateDetector.candidates(for: draft, in: library).isEmpty)
    }

    func testRecipeIsNotItsOwnDuplicate() {
        let own = library[0]
        XCTAssertTrue(DuplicateDetector.candidates(for: own, in: [own]).isEmpty)
    }
}

final class OpenFoodFactsTests: XCTestCase {

    func testParsesCompleteProductsAndSkipsIncompleteOnes() throws {
        let json = """
        {"count":3,"products":[
          {"code":"8410000000001","product_name":"Greek Style Yogurt","brands":"Brand A, Group",
           "nutriments":{"energy-kcal_100g":97,"proteins_100g":3.5,"carbohydrates_100g":4.1,"fat_100g":7.5},
           "serving_quantity":125,"serving_quantity_unit":"g","product_quantity_unit":"g"},
          {"code":"8410000000002","product_name":"Orange juice",
           "nutriments":{"energy_100g":"188","proteins_100g":0.7,"carbohydrates_100g":"10.4","fat_100g":0},
           "product_quantity_unit":"ml"},
          {"code":"8410000000003","product_name":"Mystery bar","nutriments":{"energy-kcal_100g":400,"proteins_100g":10}}
        ]}
        """
        let foods = try OpenFoodFacts.parseSearch(Data(json.utf8), retrievedAt: Date(timeIntervalSince1970: 0))
        XCTAssertEqual(foods.count, 2, "Products missing a macro are skipped, never filled in")

        let yogurt = foods[0]
        XCTAssertEqual(yogurt.id, "off:8410000000001")
        XCTAssertEqual(yogurt.brand, "Brand A")
        XCTAssertEqual(yogurt.basis, .per100g)
        XCTAssertEqual(yogurt.servingSize, 125)
        XCTAssertEqual(yogurt.source.kind, .openFoodFacts)
        XCTAssertEqual(yogurt.source.reference, "8410000000001")

        let juice = foods[1]
        XCTAssertEqual(juice.basis, .per100ml)
        XCTAssertEqual(juice.per100.energyKcal, 188 / 4.184, accuracy: 1e-9)  // kJ converted exactly
        XCTAssertEqual(juice.per100.carbohydrates, 10.4, accuracy: 1e-9)
    }

    func testSearchServiceHitsFormat() throws {
        // Shape returned by search.openfoodfacts.org: "hits", brands as an array.
        let json = """
        {"hits":[{"code":"8480000123456","product_name":"Arroz basmati","brands":["Hacendado","Mercadona"],
          "nutriments":{"energy-kcal_100g":351.3,"proteins_100g":8.1,"carbohydrates_100g":77.2,"fat_100g":0.9}},
          {"code":"1","product_name":"Sin datos","nutriments":{"energy-kcal_100g":100}}],"count":2}
        """
        let foods = try OpenFoodFacts.parseSearch(Data(json.utf8))
        XCTAssertEqual(foods.map(\.name), ["Arroz basmati"])
        XCTAssertEqual(foods.first?.brand, "Hacendado")
        XCTAssertEqual(foods.first?.per100.energyKcal ?? 0, 351.3, accuracy: 1e-9)
    }

    func testURLs() {
        XCTAssertTrue(OpenFoodFacts.searchURL(query: "yogur griego")!.absoluteString.hasPrefix("https://search.openfoodfacts.org/search?q=yogur%20griego"))
        XCTAssertTrue(OpenFoodFacts.legacySearchURL(query: "yogur griego")!.absoluteString.contains("search_terms=yogur%20griego"))
        XCTAssertEqual(OpenFoodFacts.productURL(barcode: "84 100")?.path, "/api/v2/product/84100.json")
        XCTAssertNil(OpenFoodFacts.productURL(barcode: "abc"))
    }
}

/// Section 13.2: the deterministic part of iCloud conflict handling.
/// (Device-to-device sync itself needs two Apple IDs and is documented in docs/TESTING.md.)
final class RecipeConflictResolverTests: XCTestCase {

    private func payload(_ title: String, at seconds: TimeInterval, by device: String) -> RecipeSyncPayload {
        RecipeSyncPayload(content: RecipeContent(title: title, servings: 2), modifiedAt: Date(timeIntervalSince1970: seconds), modifiedBy: device)
    }

    func testNewestEditWinsAndLoserIsPreserved() {
        let local = payload("Local edit", at: 200, by: "A")
        let server = payload("Server edit", at: 100, by: "B")
        let resolution = RecipeConflictResolver.resolve(local: local, server: server)
        XCTAssertTrue(resolution.localWins)
        XCTAssertEqual(resolution.winner.content.title, "Local edit")
        XCTAssertEqual(resolution.preservedCopy?.title, "Server edit (conflicted copy)")
    }

    func testServerWinsWhenNewer() {
        let resolution = RecipeConflictResolver.resolve(local: payload("Old", at: 100, by: "A"), server: payload("New", at: 300, by: "B"))
        XCTAssertFalse(resolution.localWins)
        XCTAssertEqual(resolution.preservedCopy?.title, "Old (conflicted copy)")
    }

    func testIdenticalContentIsNotAConflict() {
        let resolution = RecipeConflictResolver.resolve(local: payload("Same", at: 100, by: "A"), server: payload("Same", at: 300, by: "B"))
        XCTAssertNil(resolution.preservedCopy)
    }

    func testTieIsDeterministicOnBothDevices() {
        let a = payload("From A", at: 100, by: "A")
        let b = payload("From B", at: 100, by: "B")
        let onDeviceA = RecipeConflictResolver.resolve(local: a, server: b)
        let onDeviceB = RecipeConflictResolver.resolve(local: b, server: a)
        XCTAssertEqual(onDeviceA.winner, onDeviceB.winner, "Both iPhones must converge on the same version")
    }

    func testPayloadRoundTripIsLossless() throws {
        var content = RecipeContent(title: "Round trip", servings: 3)
        content.ingredients = [RecipeIngredient(name: "Oats", quantity: 80, unit: .gram, food: FoodCatalog.bundled.food(withID: "oats-rolled"))]
        content.nutritionMode = .manual(perServing: Macros(energyKcal: 300, protein: 10, carbohydrates: 50, fat: 6), source: .userEntered)
        let payload = RecipeSyncPayload(content: content, modifiedAt: Date(timeIntervalSinceReferenceDate: 123_456.789), modifiedBy: "device")
        XCTAssertEqual(try RecipeSyncPayload.decode(payload.encoded()), payload)
    }
}

final class AggregatorTests: XCTestCase {

    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Madrid")!
        calendar.firstWeekday = 2
        return calendar
    }()

    private func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: y, month: m, day: d, hour: h))!
    }

    func testDailySeriesWeeklyAndAverages() {
        let items = [
            LoggedNutrition(date: date(2026, 11, 23, 8), macros: Macros(energyKcal: 500, protein: 30, carbohydrates: 50, fat: 10), status: .complete),
            LoggedNutrition(date: date(2026, 11, 23, 20), macros: Macros(energyKcal: 700, protein: 40, carbohydrates: 60, fat: 20), status: .estimated),
            LoggedNutrition(date: date(2026, 11, 25, 13), macros: Macros(energyKcal: 600, protein: 20, carbohydrates: 70, fat: 15), status: .complete),
            LoggedNutrition(date: date(2026, 12, 1, 13), macros: Macros(energyKcal: 999), status: .complete) // next week
        ]
        let week = NutritionAggregator.weekInterval(containing: date(2026, 11, 25), calendar: calendar)
        let series = NutritionAggregator.dailySeries(items: items, water: [(date(2026, 11, 23), 500), (date(2026, 11, 23, 18), 250)], in: week, calendar: calendar)
        XCTAssertEqual(series.count, 7)
        XCTAssertEqual(series[0].macros.energyKcal, 1200)       // Monday 23rd
        XCTAssertEqual(series[0].status, .estimated)
        XCTAssertEqual(series[0].waterMl, 750)
        XCTAssertEqual(series[2].macros.energyKcal, 600)        // Wednesday 25th
        XCTAssertFalse(series[1].hasEntries)
        XCTAssertEqual(NutritionAggregator.average(of: series).energyKcal, 900, accuracy: 1e-9)
        XCTAssertEqual(NutritionAggregator.average(of: series, loggedDaysOnly: false).energyKcal, 1800.0 / 7, accuracy: 1e-9)
    }

    func testMonthIntervalHasAllDays() {
        let month = NutritionAggregator.monthInterval(containing: date(2026, 2, 10), calendar: calendar)
        XCTAssertEqual(NutritionAggregator.days(in: month, calendar: calendar).count, 28)
    }

    func testTargetProgressIsDescriptiveOnly() {
        XCTAssertEqual(TargetProgress(consumed: 1500, target: 2000).fraction, 0.75)
        XCTAssertEqual(TargetProgress(consumed: 2500, target: 2000).difference, -500)
        XCTAssertNil(TargetProgress(consumed: 1500, target: nil).fraction)
        XCTAssertNil(TargetProgress(consumed: 1500, target: 0).fraction, "A zero target means no target")
    }

    func testDayKeyUsesCalendarTimeZone() {
        XCTAssertEqual(DayKey.key(for: date(2026, 3, 5, 0), calendar: calendar), "2026-03-05")
    }
}

/// Section 13.4: notifications are independent per profile.
final class NotificationPlannerTests: XCTestCase {

    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Madrid")!
        return calendar
    }()

    func testIdentifiersAreScopedToTheProfile() {
        let son = UUID(), dad = UUID()
        var sonSettings = NotificationSettings(mealRemindersEnabled: true)
        sonSettings.mealReminders = [.init(meal: .breakfast, isEnabled: true, minutes: 7 * 60 + 30)]
        let dadSettings = NotificationSettings(waterRemindersEnabled: true, waterIntervalMinutes: 180, waterStartMinutes: 9 * 60, waterEndMinutes: 18 * 60)
        let now = calendar.date(from: DateComponents(year: 2026, month: 11, day: 29, hour: 10))!

        let sonPlan = NotificationPlanner.plan(profileID: son, settings: sonSettings, todaySummary: nil, targets: nil, now: now, calendar: calendar)
        let dadPlan = NotificationPlanner.plan(profileID: dad, settings: dadSettings, todaySummary: nil, targets: nil, now: now, calendar: calendar)

        XCTAssertEqual(sonPlan.map(\.identifier), ["nutifit.\(son.uuidString).meal.breakfast"])
        XCTAssertEqual(sonPlan.first?.trigger, .daily(hour: 7, minute: 30))
        XCTAssertEqual(dadPlan.count, 4) // 09:00, 12:00, 15:00, 18:00
        XCTAssertTrue(dadPlan.allSatisfy { $0.identifier.hasPrefix(NotificationPlanner.identifierPrefix(for: dad)) })
        XCTAssertTrue(sonPlan.allSatisfy { !$0.identifier.contains(dad.uuidString) })
    }

    func testDisabledSettingsScheduleNothing() {
        let plan = NotificationPlanner.plan(profileID: UUID(), settings: NotificationSettings(), todaySummary: nil, targets: nil, now: Date(), calendar: calendar)
        XCTAssertTrue(plan.isEmpty)
    }

    func testDailySummaryIsNeutralAndOnlyInTheFuture() {
        let settings = NotificationSettings(dailySummaryEnabled: true, dailySummaryMinutes: 21 * 60)
        let now = calendar.date(from: DateComponents(year: 2026, month: 11, day: 29, hour: 22))!   // after today's time
        let plan = NotificationPlanner.plan(profileID: UUID(), settings: settings, todaySummary: Macros(energyKcal: 1800), targets: nil, now: now, calendar: calendar, summaryDays: 3)
        XCTAssertEqual(plan.count, 2, "Today's 21:00 has passed")
        let text = NotificationPlanner.summaryText(Macros(energyKcal: 1834.4, protein: 120.04, carbohydrates: 200, fat: 61.25), targets: Macros(energyKcal: 2200))
        XCTAssertEqual(text, "Logged so far today: 1834 kcal of 2200 kcal · Protein 120 g · Carbs 200 g · Fat 61.3 g.")
    }
}
