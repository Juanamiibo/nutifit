#if canImport(SwiftData)
import Foundation
import SQLite3
import SwiftData
import Testing
import NutriFitCore
@testable import NutriFitData

/// Data written to disk must survive closing and reopening the app.
@MainActor
@Suite("On-disk persistence", .serialized)
struct PersistenceTests {
    private let day = DayKey(rawValue: 20261201)!

    @Test func dataSurvivesReopeningTheStores() throws {
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        let profileID: UUID
        let recipeID: UUID
        do {
            // First "launch": write data, then let the container go away.
            let stack = try TestStack(location: .onDisk(directory: directory))
            let profile = try ProfileStore(context: stack.context, maximumProfiles: 2).create(name: "Juan")
            profileID = profile.id
            try DiaryStore(context: stack.context, profileID: profileID)
                .add(name: "Oats", mealType: .breakfast, nutrients: Nutrients(energyKcal: 380, protein: 13, carbohydrates: 60, fat: 7), on: day)
            try WaterStore(context: stack.context, profileID: profileID).add(milliliters: 250, on: day)
            recipeID = try RecipeStore(context: stack.context).create(RecipeDraft(title: "Lentil stew")).id
        }

        // Second "launch": a brand-new container on the same files.
        let reopened = try TestStack(location: .onDisk(directory: directory))
        let profile = try #require(try ProfileStore(context: reopened.context).profile(id: profileID))
        #expect(profile.name == "Juan")
        let entries = try DiaryStore(context: reopened.context, profileID: profileID).entries(on: day)
        #expect(entries.map(\.name) == ["Oats"])
        #expect(entries.first?.nutrients == Nutrients(energyKcal: 380, protein: 13, carbohydrates: 60, fat: 7))
        #expect(try WaterStore(context: reopened.context, profileID: profileID).total(on: day) == 250)
        #expect(try RecipeStore(context: reopened.context).recipe(id: recipeID)?.title == "Lentil stew")
    }

    @Test func libraryAndPrivateDataUseSeparateFiles() throws {
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        do {
            let stack = try TestStack(location: .onDisk(directory: directory))
            let profile = try ProfileStore(context: stack.context, maximumProfiles: 2).create(name: "Juan")
            try DiaryStore(context: stack.context, profileID: profile.id)
                .add(name: "Oats", mealType: .breakfast, nutrients: .zero, on: day)
            try WaterStore(context: stack.context, profileID: profile.id).add(milliliters: 250, on: day)
            try RecipeStore(context: stack.context).create(RecipeDraft(
                title: "Lentil stew",
                ingredients: IngredientLineParser.parseList("300 g lentils\n2 carrots")
            ))
        }

        let libraryURL = PersistenceController.storeURL(named: PersistenceController.libraryStoreName, in: directory)
        let privateURL = PersistenceController.storeURL(named: PersistenceController.privateStoreName, in: directory)

        // Count the rows actually written to each SQLite file (nil = table absent).
        let library = try SQLiteRowCounter(url: libraryURL)
        let personal = try SQLiteRowCounter(url: privateURL)
        let personalTables = ["ZPROFILE", "ZDIARYENTRY", "ZWATERENTRY"]
        for table in ["ZRECIPE", "ZRECIPEINGREDIENT"] + personalTables {
            print("rows in \(table): Library.store=\(String(describing: library.rows(in: table))) Private.store=\(String(describing: personal.rows(in: table)))")
        }

        #expect(library.rows(in: "ZRECIPE") == 1)
        #expect(library.rows(in: "ZRECIPEINGREDIENT") == 2)
        #expect((personal.rows(in: "ZRECIPE") ?? 0) == 0, "No recipe may be stored in Private.store")
        #expect((personal.rows(in: "ZRECIPEINGREDIENT") ?? 0) == 0, "No ingredient may be stored in Private.store")
        for table in personalTables {
            #expect(personal.rows(in: table) == 1, "Private.store must hold the \(table) row")
            #expect((library.rows(in: table) ?? 0) == 0, "Library.store must not hold any \(table) row")
        }
    }
}

/// Reads row counts straight from a SQLite file, bypassing SwiftData.
private final class SQLiteRowCounter {
    private var handle: OpaquePointer?

    init(url: URL) throws {
        guard sqlite3_open_v2(url.path(percentEncoded: false), &handle, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK else {
            sqlite3_close(handle)
            throw CocoaError(.fileReadUnknown)
        }
    }

    deinit {
        sqlite3_close(handle)
    }

    /// Number of rows in `table`, or nil if the table does not exist.
    func rows(in table: String) -> Int? {
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        guard sqlite3_prepare_v2(handle, "SELECT COUNT(*) FROM \(table)", -1, &statement, nil) == SQLITE_OK,
              sqlite3_step(statement) == SQLITE_ROW else {
            return nil
        }
        return Int(sqlite3_column_int64(statement, 0))
    }
}
#endif
