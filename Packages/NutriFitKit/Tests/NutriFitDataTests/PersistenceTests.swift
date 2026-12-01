#if canImport(SwiftData)
import Foundation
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
            let profile = try ProfileStore(context: stack.context).create(name: "Juan")
            profileID = profile.id
            try DiaryStore(context: stack.context, profileID: profileID)
                .add(name: "Oats", mealType: .breakfast, nutrients: Nutrients(energyKcal: 380, protein: 13, carbohydrates: 60, fat: 7), on: day)
            try WaterStore(context: stack.context, profileID: profileID).add(milliliters: 250, on: day)
            recipeID = try RecipeStore(context: stack.context).create(title: "Lentil stew").id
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
            try ProfileStore(context: stack.context).create(name: "Juan")
            try RecipeStore(context: stack.context).create(title: "Lentil stew")
        }

        let libraryURL = PersistenceController.storeURL(named: PersistenceController.libraryStoreName, in: directory)
        let privateURL = PersistenceController.storeURL(named: PersistenceController.privateStoreName, in: directory)
        #expect(FileManager.default.fileExists(atPath: libraryURL.path(percentEncoded: false)))
        #expect(FileManager.default.fileExists(atPath: privateURL.path(percentEncoded: false)))

        // SQLite keeps each table's CREATE statement as plain text in the file (or in
        // its write-ahead log before a checkpoint). The library file must contain the
        // recipe table and no personal table; the private file the opposite.
        let library = try sqliteText(at: libraryURL)
        let personal = try sqliteText(at: privateURL)
        #expect(library.contains("ZRECIPE"))
        for table in ["ZPROFILE", "ZDIARYENTRY", "ZWATERENTRY"] {
            #expect(!library.contains(table), "Library.store must not contain \(table)")
            #expect(personal.contains(table), "Private.store must contain \(table)")
        }
        #expect(!personal.contains("ZRECIPE"))
    }

    /// The bytes of a SQLite store and its write-ahead log, as ASCII text
    /// (non-ASCII bytes become replacement characters).
    private func sqliteText(at url: URL) throws -> String {
        var data = try Data(contentsOf: url)
        let wal = URL(fileURLWithPath: url.path(percentEncoded: false) + "-wal")
        if let walData = try? Data(contentsOf: wal) {
            data.append(walData)
        }
        return String(decoding: data, as: Unicode.ASCII.self)
    }
}
#endif
