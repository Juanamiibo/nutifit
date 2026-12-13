#if canImport(SwiftData)
import Foundation
import NutriFitCore

/// One file of a Recipe Builder folder, read but not imported yet.
public struct RecipeFolderItem: Identifiable, Sendable {
    public var id: String { fileName }
    public let fileName: String
    /// The recipe, or nil when the file could not be read (see `problem`).
    public let recipe: ImportedRecipeFile?
    /// Why the file could not be read.
    public let problem: String?
    /// The picture as stored in the folder (not resized yet).
    public let imageData: Data?
    /// The file names a picture that is not in the folder.
    public let imageNotFound: Bool

    public init(fileName: String, recipe: ImportedRecipeFile?, problem: String?, imageData: Data?, imageNotFound: Bool) {
        self.fileName = fileName
        self.recipe = recipe
        self.problem = problem
        self.imageData = imageData
        self.imageNotFound = imageNotFound
    }
}

/// How a file relates to the recipes already in the library.
public enum RecipeFileStatus: Equatable, Sendable {
    case new
    /// Imported before (same ID): skipped.
    case alreadyInLibrary
    /// Another recipe looks the same (titles of the existing recipes).
    case possibleDuplicate(of: [String])
}

/// Reads a folder made by the NutriFit Recipe Builder: its `recipes` subfolder
/// (or the folder itself if it has none) and the images the recipes name.
/// Reading never changes anything; the user reviews the list before importing.
public enum RecipeFolderReader {
    /// - Parameter folder: the chosen folder, already accessible (security scope started).
    public static func read(folder: URL) throws -> [RecipeFolderItem] {
        let recipesFolder = folder.appending(path: "recipes", directoryHint: .isDirectory)
        var isDirectory: ObjCBool = false
        let source = FileManager.default.fileExists(atPath: recipesFolder.path(percentEncoded: false), isDirectory: &isDirectory)
            && isDirectory.boolValue ? recipesFolder : folder

        let names: [String]
        do {
            names = try FileManager.default.contentsOfDirectory(atPath: source.path(percentEncoded: false))
        } catch {
            throw NutriFitError(error, operation: "open the folder")
        }

        return RecipeFileImporter.recipeFileNames(in: names).map { name in
            let url = source.appending(path: name, directoryHint: .notDirectory)
            guard let data = coordinatedRead(url) else {
                return RecipeFolderItem(fileName: name, recipe: nil, problem: "The file could not be opened.", imageData: nil, imageNotFound: false)
            }
            do {
                let recipe = try RecipeFileImporter.parse(data)
                let imageData = recipe.imagePath.flatMap { coordinatedRead(folder.appending(path: $0, directoryHint: .notDirectory)) }
                return RecipeFolderItem(
                    fileName: name, recipe: recipe, problem: nil,
                    imageData: imageData, imageNotFound: recipe.imagePath != nil && imageData == nil
                )
            } catch {
                return RecipeFolderItem(
                    fileName: name, recipe: nil,
                    problem: NutriFitError(error, operation: "read the file").localizedDescription,
                    imageData: nil, imageNotFound: false
                )
            }
        }
    }

    /// Reads a file through a file coordinator, which also downloads files that
    /// iCloud Drive has not downloaded yet.
    private static func coordinatedRead(_ url: URL) -> Data? {
        var coordinationError: NSError?
        var data: Data?
        NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &coordinationError) { readURL in
            data = try? Data(contentsOf: readURL)
        }
        return data
    }
}

extension RecipeStore {
    /// Whether a file is new, already imported, or looks like an existing recipe.
    public func status(of file: ImportedRecipeFile) throws -> RecipeFileStatus {
        if try recipe(id: file.id) != nil {
            return .alreadyInLibrary
        }
        let duplicates = try possibleDuplicates(of: file.draft)
        return duplicates.isEmpty ? .new : .possibleDuplicate(of: duplicates.map(\.title))
    }

    /// Imports one file with its picture (already prepared by the caller, for
    /// example resized). The recipe keeps the file's ID.
    @discardableResult
    public func importFile(_ file: ImportedRecipeFile, imageData: Data?) throws -> Recipe {
        var draft = file.draft
        draft.imageData = imageData
        return try create(draft, id: file.id)
    }
}
#endif
