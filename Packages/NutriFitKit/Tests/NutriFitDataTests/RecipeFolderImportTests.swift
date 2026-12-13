#if canImport(SwiftData)
import Foundation
import SwiftData
import Testing
import NutriFitCore
@testable import NutriFitData

/// Importing a folder made by the NutriFit Recipe Builder (tools/recipe-builder).
@MainActor
@Suite("Recipe Builder folder import", .serialized)
struct RecipeFolderImportTests {
    private static let curryID = UUID(uuidString: "0FB6F613-0F82-4C0D-8D5C-C7B830455A1A")!

    /// A recipe file as the Python program writes it.
    private func recipeJSON(uuid: String, number: Int, name: String, image: String?, kcal: String = "450") -> String {
        """
        {
          "format": "nutrifit-recipe", "formatVersion": 1, "id": \(number), "uuid": "\(uuid)",
          "name": "\(name)", "description": "", "category": "lunch", "tags": ["Cena", "rápida"],
          "sourceUrl": "https://cookidoo.es/recipes/recipe/es-ES/r\(number)", "sourcePlatform": "Cookidoo",
          "servings": 4, "prepMinutes": 10, "cookMinutes": 25,
          "ingredients": [
            {"text": "400 g de pechuga de pollo", "quantity": 400, "unit": "g", "name": "pechuga de pollo"},
            {"text": "1 cebolla", "quantity": 1, "unit": null, "name": "cebolla"}
          ],
          "instructions": ["Trocea la cebolla.", "Cocina 20 min."],
          "nutrition": {"basis": "perServing", "kcal": \(kcal), "protein": 35.5, "carbohydrates": 12, "fat": 28},
          "thermomix": true,
          "image": "\(image ?? "images/placeholder.png")", "imageIsPlaceholder": \(image == nil),
          "createdAt": "2026-12-08T21:31:56Z", "updatedAt": "2026-12-08T21:31:56Z"
        }
        """
    }

    /// recipes/ with three files (one with a picture, one without, one broken), images/ and index.json.
    private func makeFolder() throws -> URL {
        let folder = try makeTemporaryDirectory()
        let recipes = folder.appending(path: "recipes", directoryHint: .isDirectory)
        let images = folder.appending(path: "images", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: recipes, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: images, withIntermediateDirectories: true)
        try Data(recipeJSON(uuid: Self.curryID.uuidString, number: 1, name: "Pollo al curry", image: "images/0001-pollo-al-curry.jpg").utf8)
            .write(to: recipes.appending(path: "0001-pollo-al-curry.json"))
        try Data(recipeJSON(uuid: "8B51CC81-1602-42BA-85B0-C68B3EA6C493", number: 2, name: "Lentejas", image: nil, kcal: "null").utf8)
            .write(to: recipes.appending(path: "0002-lentejas.json"))
        try Data("{ broken".utf8).write(to: recipes.appending(path: "0003-roto.json"))
        try Data([0xFF, 0xD8, 0xFF, 0x01]).write(to: images.appending(path: "0001-pollo-al-curry.jpg"))
        try Data("{}".utf8).write(to: folder.appending(path: "index.json"))
        return folder
    }

    @Test func readingTheFolderChangesNothingAndReportsEachFile() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let items = try RecipeFolderReader.read(folder: folder)

        #expect(items.map(\.fileName) == ["0001-pollo-al-curry.json", "0002-lentejas.json", "0003-roto.json"])
        #expect(items[0].recipe?.id == Self.curryID)
        #expect(items[0].imageData == Data([0xFF, 0xD8, 0xFF, 0x01]))
        #expect(!items[0].imageNotFound)
        #expect(items[1].imageData == nil && !items[1].imageNotFound, "Placeholder: no picture, nothing missing")
        #expect(items[1].recipe?.missing == ["Nutrition (only partly known)"], "kcal unknown, the other three known")
        #expect(items[2].recipe == nil)
        #expect(items[2].problem != nil)
    }

    @Test func choosingTheRecipesSubfolderAlsoWorks() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let items = try RecipeFolderReader.read(folder: folder.appending(path: "recipes", directoryHint: .isDirectory))
        #expect(items.count == 3)
        #expect(items[0].imageNotFound, "Images are outside the chosen folder: reported, not guessed")
    }

    @Test func importKeepsTheFileIDAndEveryField() throws {
        let stack = try TestStack()
        let store = RecipeStore(context: stack.context)
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let item = try RecipeFolderReader.read(folder: folder)[0]
        let file = try #require(item.recipe)

        #expect(try store.status(of: file) == .new)
        try store.importFile(file, imageData: item.imageData)

        let recipe = try #require(try store.recipe(id: Self.curryID))
        #expect(recipe.title == "Pollo al curry")
        #expect(recipe.meals == [.lunch, .dinner])
        #expect(recipe.servings == 4)
        #expect(recipe.prepMinutes == 35)
        #expect(recipe.prepMethod == .thermomix)
        #expect(recipe.sortedIngredients.map(\.line) == [
            IngredientLine(quantity: 400, unit: "g", name: "pechuga de pollo"),
            IngredientLine(quantity: 1, name: "cebolla")
        ])
        #expect(recipe.nutrition == RecipeNutrition(values: Nutrients(energyKcal: 450, protein: 35.5, carbohydrates: 12, fat: 28), basis: .perServing))
        #expect(recipe.nutritionSource == .manual)
        #expect(recipe.source == "https://cookidoo.es/recipes/recipe/es-ES/r1")
        #expect(recipe.notes.contains("Tags: rápida"))
        #expect(recipe.imageData == Data([0xFF, 0xD8, 0xFF, 0x01]))
        #expect(recipe.syncChanged, "Shared with the other iPhone at the next sync")
    }

    @Test func theSameFileIsNeverImportedTwice() throws {
        let stack = try TestStack()
        let store = RecipeStore(context: stack.context)
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = try #require(try RecipeFolderReader.read(folder: folder)[0].recipe)
        try store.importFile(file, imageData: nil)

        #expect(try store.status(of: file) == .alreadyInLibrary)
        #expect(throws: NutriFitError.self) { try store.importFile(file, imageData: nil) }
        #expect(try store.count() == 1)
    }

    @Test func aRecipeWithTheSameTitleIsFlagged() throws {
        let stack = try TestStack()
        let store = RecipeStore(context: stack.context)
        try store.create(RecipeDraft(title: "Pollo al Curry", servings: 2))
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = try #require(try RecipeFolderReader.read(folder: folder)[0].recipe)

        #expect(try store.status(of: file) == .possibleDuplicate(of: ["Pollo al Curry"]))
        // The user may still import it: nothing is merged or replaced.
        try store.importFile(file, imageData: nil)
        #expect(try store.count() == 2)
    }

    @Test func importedRecipesSurviveReopening() throws {
        let folder = try makeFolder()
        let storeFolder = try makeTemporaryDirectory()
        defer {
            try? FileManager.default.removeItem(at: folder)
            try? FileManager.default.removeItem(at: storeFolder)
        }
        let file = try #require(try RecipeFolderReader.read(folder: folder)[0].recipe)
        do {
            let stack = try TestStack(location: .onDisk(directory: storeFolder))
            try RecipeStore(context: stack.context).importFile(file, imageData: nil)
        }
        let reopened = try TestStack(location: .onDisk(directory: storeFolder))
        #expect(try RecipeStore(context: reopened.context).recipe(id: Self.curryID)?.title == "Pollo al curry")
    }
}
#endif
