import XCTest
import SwiftData
@testable import NutiFit

/// Requirement 13.2 with the real sync engine and real files: two simulated iPhones
/// (two separate stores, two installation ids) share one folder on disk, the way two
/// iPhones share an iCloud Drive folder. iCloud Drive's own transport between devices
/// is not part of this test (see docs/PRUEBAS.md for the manual device test).
@MainActor
final class SharedLibrarySyncTests: XCTestCase {
    private var folder: URL!
    private var sonContainer: ModelContainer!
    private var dadContainer: ModelContainer!
    private var son: SharedLibrarySyncEngine!
    private var dad: SharedLibrarySyncEngine!

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appending(path: "SharedLibrary-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        sonContainer = try ModelContainerFactory.makeTemporary()
        dadContainer = try ModelContainerFactory.makeTemporary()
        son = SharedLibrarySyncEngine(modelContainer: sonContainer, deviceID: "son")
        dad = SharedLibrarySyncEngine(modelContainer: dadContainer, deviceID: "dad")
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: folder)
    }

    private func repository(_ container: ModelContainer, device: String) -> RecipeRepository {
        RecipeRepository(context: container.mainContext, sync: LocalOnlyLibrarySync(), deviceID: device)
    }

    private func titles(_ container: ModelContainer) throws -> [String] {
        // A fresh context reads what the sync engine saved.
        try ModelContext(container).fetch(FetchDescriptor<Recipe>(sortBy: [SortDescriptor(\.title)])).map(\.title)
    }

    private func syncBoth() async throws {
        for _ in 0..<2 {
            _ = try await son.sync(folder: folder)
            _ = try await dad.sync(folder: folder)
        }
    }

    func testFolderLayoutAndFirstUpload() async throws {
        try repository(sonContainer, device: "son").create(RecipeContent(title: "Soup", servings: 2))
        let report = try await son.sync(folder: folder)
        XCTAssertEqual(report.written, 1)
        XCTAssertTrue(FileManager.default.fileExists(atPath: folder.appending(path: "NutiFit Library.json").path))
        let ownFiles = try FileManager.default.contentsOfDirectory(atPath: folder.appending(path: "devices/son").path)
        XCTAssertEqual(ownFiles.count, 1)
    }

    func testRecipeAddedOnOneIPhoneAppearsOnTheOther() async throws {
        try repository(sonContainer, device: "son").create(RecipeContent(title: "Lentil Soup", servings: 4))
        try repository(dadContainer, device: "dad").create(RecipeContent(title: "Dad's Stew", servings: 2))
        try await syncBoth()
        XCTAssertEqual(try titles(sonContainer), ["Dad's Stew", "Lentil Soup"])
        XCTAssertEqual(try titles(dadContainer), ["Dad's Stew", "Lentil Soup"])
    }

    func testEditAndDeleteReachTheOtherIPhone() async throws {
        let recipe = try repository(sonContainer, device: "son").create(RecipeContent(title: "Soup", servings: 2))
        try await syncBoth()

        var edited = recipe.content
        edited.title = "Soup v2"
        try repository(sonContainer, device: "son").update(recipe, with: edited)
        try await syncBoth()
        XCTAssertEqual(try titles(dadContainer), ["Soup v2"])

        let dadContext = dadContainer.mainContext
        let dadCopy = try XCTUnwrap(try dadContext.fetch(FetchDescriptor<Recipe>()).first)
        try RecipeRepository(context: dadContext, sync: LocalOnlyLibrarySync(), deviceID: "dad").delete(dadCopy)
        try await syncBoth()
        XCTAssertEqual(try titles(sonContainer), [], "Deletion reaches the other iPhone")
    }

    func testConcurrentEditsProduceOneConflictCopyOnBoth() async throws {
        let recipe = try repository(sonContainer, device: "son").create(RecipeContent(title: "Soup", servings: 2))
        try await syncBoth()

        var sonEdit = recipe.content
        sonEdit.title = "Soup with chorizo"
        try repository(sonContainer, device: "son").update(recipe, with: sonEdit)

        let dadRecipe = try XCTUnwrap(try dadContainer.mainContext.fetch(FetchDescriptor<Recipe>()).first)
        var dadEdit = dadRecipe.content
        dadEdit.title = "Soup without salt"
        try repository(dadContainer, device: "dad").update(dadRecipe, with: dadEdit)

        try await syncBoth()
        let expected = ["Soup with chorizo", "Soup without salt"].sorted()
        let sonTitles = try titles(sonContainer)
        XCTAssertEqual(sonTitles.count, 2)
        XCTAssertEqual(sonTitles, try titles(dadContainer), "Both iPhones converge to the same library")
        XCTAssertTrue(sonTitles.contains { $0.hasSuffix("(conflicted copy)") })
        XCTAssertEqual(Set(sonTitles.map { $0.replacingOccurrences(of: " (conflicted copy)", with: "") }), Set(expected))
    }

    func testSyncIsIdempotent() async throws {
        try repository(sonContainer, device: "son").create(RecipeContent(title: "Soup", servings: 2))
        try await syncBoth()
        let again = try await son.sync(folder: folder)
        XCTAssertEqual(again.appliedLocally, 0)
        XCTAssertEqual(again.written, 0)
    }

    func testCorruptFileIsSkippedNotFatal() async throws {
        let dadFolder = folder.appending(path: "devices/dad", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: dadFolder, withIntermediateDirectories: true)
        try Data("{not json".utf8).write(to: dadFolder.appending(path: "\(UUID().uuidString).json"))
        try repository(sonContainer, device: "son").create(RecipeContent(title: "Soup", servings: 2))
        let report = try await son.sync(folder: folder)
        XCTAssertEqual(report.unreadableFiles, 1)
        XCTAssertEqual(report.written, 1)
    }

    func testDiaryDataNeverReachesTheFolder() async throws {
        let profile = try ProfileRepository(context: sonContainer.mainContext).create(name: "Juan")
        try DiaryRepository(context: sonContainer.mainContext).log(.quickAdd(Macros(energyKcal: 500, protein: 1, carbohydrates: 1, fat: 1)),
                                                                 name: "Secret snack", quantity: 1, unit: .serving, meal: .snack, at: Date(), profileID: profile.id)
        try repository(sonContainer, device: "son").create(RecipeContent(title: "Soup", servings: 2))
        _ = try await son.sync(folder: folder)

        let enumerator = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil)
        var allText = ""
        while let url = enumerator?.nextObject() as? URL {
            if let data = try? Data(contentsOf: url) { allText += String(decoding: data, as: UTF8.self) }
        }
        XCTAssertTrue(allText.contains("Soup"))
        XCTAssertFalse(allText.contains("Secret snack"), "Private diary data must never be written to the shared folder")
        XCTAssertFalse(allText.contains("Juan"))
    }
}

/// Requirement 8.3: private backup and restore.
@MainActor
final class PrivateBackupTests: XCTestCase {

    func testBackupRestoresEverythingIntoAnEmptyIPhone() throws {
        let original = try ModelContainerFactory.makeTemporary()
        let context = original.mainContext
        let profiles = ProfileRepository(context: context)
        let son = try profiles.create(name: "Juan", goal: .muscleGain)
        let dad = try profiles.create(name: "Dad")
        try profiles.updateTargets(son, goal: .muscleGain, calories: 2800, protein: 150, carbohydrates: nil, fat: nil)
        let diary = DiaryRepository(context: context)
        let banana = FoodCatalog.bundled.food(withID: "banana")!
        try diary.log(.food(banana), quantity: 120, unit: .gram, meal: .breakfast, at: Date(), profileID: son.id)
        try diary.log(.food(banana), quantity: 80, unit: .gram, meal: .snack, at: Date(), profileID: dad.id)
        try diary.addWater(500, at: Date(), profileID: dad.id)
        try diary.saveCustomMeal(name: "Usual", components: [MealComponent(item: .food(banana), quantity: 100, unit: .gram)], profileID: son.id)

        let data = try PrivateBackup.make(from: context).encoded()

        let restoredContainer = try ModelContainerFactory.makeTemporary()
        let restoredContext = restoredContainer.mainContext
        let summary = try PrivateBackup.decode(data).restore(into: restoredContext)
        XCTAssertEqual(summary.profiles, 2)
        XCTAssertEqual(summary.diaryEntries, 2)
        XCTAssertEqual(summary.waterEntries, 1)

        let restoredSon = try XCTUnwrap(try restoredContext.fetch(FetchDescriptor<Profile>()).first { $0.id == son.id })
        XCTAssertEqual(restoredSon.calorieTarget, 2800)
        let today = NutritionAggregator.dayInterval(containing: Date(), calendar: .current)
        let restoredDiary = DiaryRepository(context: restoredContext)
        XCTAssertEqual(restoredDiary.entries(profileID: son.id, in: today).map(\.quantity), [120], "Profiles stay separated after restore")
        XCTAssertEqual(restoredDiary.entries(profileID: dad.id, in: today).map(\.quantity), [80])

        // Restoring twice adds nothing.
        XCTAssertEqual(try PrivateBackup.decode(data).restore(into: restoredContext).total, 0)
    }

    func testBackupContainsNoRecipes() throws {
        let container = try ModelContainerFactory.makeTemporary()
        try RecipeRepository(context: container.mainContext, sync: LocalOnlyLibrarySync(), deviceID: "d").create(RecipeContent(title: "Shared Soup", servings: 2))
        let text = String(decoding: try PrivateBackup.make(from: container.mainContext).encoded(), as: UTF8.self)
        XCTAssertFalse(text.contains("Shared Soup"))
    }

    func testInvalidBackupIsRejected() {
        XCTAssertThrowsError(try PrivateBackup.decode(Data("hello".utf8)))
    }

    func testFoldersMustBeSeparate() {
        let library = URL(fileURLWithPath: "/tmp/iCloud/NutiFit Recipes", isDirectory: true)
        XCTAssertTrue(FolderAccess.url(library.appending(path: "Backup"), isInside: library))
        XCTAssertFalse(FolderAccess.url(URL(fileURLWithPath: "/tmp/iCloud/NutiFit Backup"), isInside: library))
        XCTAssertFalse(FolderAccess.url(URL(fileURLWithPath: "/tmp/iCloud/NutiFit Recipes 2"), isInside: library))
    }
}
