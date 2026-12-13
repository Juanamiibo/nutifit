#if canImport(SwiftData)
import Foundation
import SwiftData
import Testing
import NutriFitCore
@testable import NutriFitData

/// Phase 9: two iPhones (two separate databases) sharing one folder.
@MainActor
@Suite("Shared library sync", .serialized)
struct SharedLibrarySyncTests {
    /// One simulated iPhone: its own database and device identifier.
    @MainActor
    private struct Phone {
        let stack: TestStack
        let deviceID: String
        let folder: URL
        var recipes: RecipeStore { RecipeStore(context: stack.context) }

        init(_ deviceID: String, folder: URL) throws {
            stack = try TestStack()
            self.deviceID = deviceID
            self.folder = folder
        }

        @discardableResult
        func sync() throws -> SyncReport {
            try SharedLibrarySync(context: stack.context, folder: folder, deviceID: deviceID).run()
        }

        func recipe(_ title: String) throws -> Recipe? {
            try recipes.allRecipes().first { $0.title == title }
        }
    }

    private let chicken = FoodCatalog.food(id: "usda:171077")!

    /// A sync that had nothing to do (the recipe files in the folder are only counted).
    private func nothingToDo(_ report: SyncReport) -> Bool {
        var empty = SyncReport()
        empty.filesInFolder = report.filesInFolder
        return report == empty
    }

    private func makePhones() throws -> (Phone, Phone, URL) {
        let folder = try makeTemporaryDirectory()
        return (try Phone("juan-iphone", folder: folder), try Phone("jorge-iphone", folder: folder), folder)
    }

    @Test func aRecipeCreatedOnOneIPhoneAppearsOnTheOther() throws {
        let (juan, jorge, folder) = try makePhones()
        defer { try? FileManager.default.removeItem(at: folder) }
        let recipe = try juan.recipes.create(RecipeDraft(
            title: "Pollo con arroz", meals: [.lunch, .dinner], servings: 2,
            ingredients: IngredientLineParser.parseList("300 g chicken breast\n150 g rice"),
            nutrition: RecipeNutrition(values: Nutrients(energyKcal: 900, protein: 70, carbohydrates: 110, fat: 12), basis: .wholeRecipe),
            isFavorite: true
        ))
        try juan.recipes.link(recipe.sortedIngredients[0], to: chicken)

        #expect(try juan.sync().exported == 1)
        #expect(try jorge.sync().imported == 1)

        let copy = try #require(try jorge.recipe("Pollo con arroz"))
        #expect(copy.id == recipe.id)
        #expect(copy.meals == [.lunch, .dinner])
        #expect(copy.nutrition == recipe.nutrition)
        #expect(copy.isFavorite)
        #expect(copy.sortedIngredients.map(\.line.text) == ["300 g chicken breast", "150 g rice"])
        #expect(copy.sortedIngredients[0].food == chicken)
        #expect(copy.syncChanged == false)

        // Syncing again changes nothing on either side.
        #expect(try nothingToDo(juan.sync()))
        #expect(try nothingToDo(jorge.sync()))
    }

    @Test func personalDataIsNeverWrittenToTheFolder() throws {
        let (juan, _, folder) = try makePhones()
        defer { try? FileManager.default.removeItem(at: folder) }
        let profile = try ProfileStore(context: juan.stack.context).create(name: "Juan")
        try DiaryStore(context: juan.stack.context, profileID: profile.id)
            .add(name: "Secret breakfast", mealType: .breakfast, nutrients: .zero, on: DayKey.today())
        try juan.recipes.create(RecipeDraft(title: "Shared stew"))
        try juan.sync()

        let names = try FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false))
        #expect(names.count == 1 && names[0].hasPrefix("recipe-"))
        let text = try String(contentsOf: folder.appending(path: names[0]), encoding: .utf8)
        #expect(text.contains("Shared stew"))
        #expect(!text.contains("Secret breakfast") && !text.contains("Juan"))
    }

    @Test func editsTravelBothWays() throws {
        let (juan, jorge, folder) = try makePhones()
        defer { try? FileManager.default.removeItem(at: folder) }
        try juan.recipes.create(RecipeDraft(title: "Lentejas", servings: 4))
        try juan.sync()
        try jorge.sync()

        let theirs = try #require(try jorge.recipe("Lentejas"))
        var draft = theirs.draft
        draft.servings = 6
        try jorge.recipes.update(theirs, with: draft)
        #expect(try jorge.sync().exported == 1)
        #expect(try juan.sync().updated == 1)
        #expect(try juan.recipe("Lentejas")?.servings == 6)
    }

    @Test func editsOnBothIPhonesBecomeAConflictAndNothingIsOverwritten() throws {
        let (juan, jorge, folder) = try makePhones()
        defer { try? FileManager.default.removeItem(at: folder) }
        try juan.recipes.create(RecipeDraft(title: "Lentejas", servings: 4))
        try juan.sync()
        try jorge.sync()

        // Both change the servings while offline.
        let mine = try #require(try juan.recipe("Lentejas"))
        var a = mine.draft; a.servings = 5
        try juan.recipes.update(mine, with: a)
        let theirs = try #require(try jorge.recipe("Lentejas"))
        var b = theirs.draft; b.servings = 8
        try jorge.recipes.update(theirs, with: b)

        try jorge.sync()                       // Jorge's version reaches the folder first.
        let report = try juan.sync()
        #expect(report.conflicts == ["Lentejas"])
        #expect(mine.servings == 5, "Juan's change is not overwritten")
        #expect(mine.syncConflict?.servings == 8, "The other version is kept for the decision")

        // Juan keeps his version; it is shared at the next sync and wins on Jorge's iPhone.
        try SharedLibrarySync(context: juan.stack.context, folder: folder, deviceID: juan.deviceID).resolveConflict(mine, keepThisIPhone: true)
        #expect(try juan.sync().exported == 1)
        #expect(try jorge.sync().updated == 1)
        #expect(try jorge.recipe("Lentejas")?.servings == 5)
    }

    @Test func choosingTheOtherVersionResolvesTheConflict() throws {
        let (juan, jorge, folder) = try makePhones()
        defer { try? FileManager.default.removeItem(at: folder) }
        try juan.recipes.create(RecipeDraft(title: "Soup", servings: 2))
        try juan.sync(); try jorge.sync()
        let mine = try #require(try juan.recipe("Soup"))
        var a = mine.draft; a.notes = "Mine"; try juan.recipes.update(mine, with: a)
        let theirs = try #require(try jorge.recipe("Soup"))
        var b = theirs.draft; b.notes = "Theirs"; try jorge.recipes.update(theirs, with: b)
        try jorge.sync(); try juan.sync()

        try SharedLibrarySync(context: juan.stack.context, folder: folder, deviceID: juan.deviceID).resolveConflict(mine, keepThisIPhone: false)
        #expect(mine.notes == "Theirs")
        #expect(mine.syncConflictJSON == nil)
        #expect(try nothingToDo(juan.sync()), "Nothing left to share")
    }

    @Test func deletionsReachTheOtherIPhone() throws {
        let (juan, jorge, folder) = try makePhones()
        defer { try? FileManager.default.removeItem(at: folder) }
        try juan.recipes.create(RecipeDraft(title: "Old recipe"))
        try juan.sync(); try jorge.sync()

        try juan.recipes.delete(try #require(try juan.recipe("Old recipe")))
        #expect(try juan.sync().exported == 1, "The deletion is written")
        #expect(try jorge.sync().deleted == 1)
        #expect(try jorge.recipe("Old recipe") == nil)
        #expect(try nothingToDo(juan.sync()), "A deleted recipe does not come back")
    }

    @Test func anEditWinsOverADeletionOnTheOtherIPhone() throws {
        let (juan, jorge, folder) = try makePhones()
        defer { try? FileManager.default.removeItem(at: folder) }
        try juan.recipes.create(RecipeDraft(title: "Tortilla", servings: 4))
        try juan.sync(); try jorge.sync()

        try juan.recipes.delete(try #require(try juan.recipe("Tortilla")))
        let theirs = try #require(try jorge.recipe("Tortilla"))
        var draft = theirs.draft; draft.servings = 2
        try jorge.recipes.update(theirs, with: draft)

        try juan.sync()                               // Juan's deletion reaches the folder.
        let report = try jorge.sync()
        #expect(report.keptEdits == ["Tortilla"], "Jorge's edit is kept and shared again")
        #expect(try jorge.recipe("Tortilla") != nil)
        #expect(try juan.sync().imported == 1, "It comes back to the iPhone that deleted it")
        #expect(try juan.recipe("Tortilla")?.servings == 2, "No work is lost")
    }

    @Test func changesMadeOfflineAreSharedLater() throws {
        let (juan, jorge, folder) = try makePhones()
        defer { try? FileManager.default.removeItem(at: folder) }
        // No sync while "offline": the changes wait, marked as changed.
        let first = try juan.recipes.create(RecipeDraft(title: "One"))
        try juan.recipes.create(RecipeDraft(title: "Two"))
        try juan.recipes.setFavorite(first, true)
        #expect(try juan.recipes.allRecipes().allSatisfy(\.syncChanged))

        #expect(try juan.sync().exported == 2)
        #expect(try jorge.sync().imported == 2)
        #expect(try jorge.recipe("One")?.isFavorite == true)
    }

    /// iCloud Drive lists a file it has not downloaded yet as ".name.icloud". Its
    /// version is unknown, so a local edit must wait instead of overwriting it.
    @Test func aFileStillDownloadingIsNotOverwritten() throws {
        let (juan, jorge, folder) = try makePhones()
        defer { try? FileManager.default.removeItem(at: folder) }
        let recipe = try juan.recipes.create(RecipeDraft(title: "Lentejas", servings: 2))
        try juan.sync()
        try jorge.sync()

        let name = SharedRecipe.fileName(for: recipe.id)
        let file = folder.appending(path: name)
        let placeholder = folder.appending(path: ".\(name).icloud")
        try FileManager.default.moveItem(at: file, to: placeholder)
        let copy = try #require(try jorge.recipe("Lentejas"))
        try jorge.recipes.update(copy, with: RecipeDraft(title: "Lentejas", servings: 4))

        let waiting = try jorge.sync()
        #expect(waiting.pendingDownloads == 1)
        #expect(waiting.filesInFolder == 1)
        #expect(waiting.exported == 0, "Not written while the file is downloading")
        #expect(!FileManager.default.fileExists(atPath: file.path(percentEncoded: false)))
        #expect(try jorge.recipe("Lentejas")?.syncChanged == true, "The edit is kept for the next sync")

        // Downloaded: the edit is sent and reaches the other iPhone.
        try FileManager.default.moveItem(at: placeholder, to: file)
        #expect(try jorge.sync().exported == 1)
        #expect(try juan.sync().updated == 1)
        #expect(try juan.recipe("Lentejas")?.servings == 4)
    }

    @Test func theReportCountsTheFilesInTheFolder() throws {
        let (juan, _, folder) = try makePhones()
        defer { try? FileManager.default.removeItem(at: folder) }
        try juan.recipes.create(RecipeDraft(title: "One"))
        try juan.recipes.create(RecipeDraft(title: "Two"))
        #expect(try juan.sync().filesInFolder == 0, "Counted before writing")
        #expect(try juan.sync().filesInFolder == 2)
    }
}
#endif
