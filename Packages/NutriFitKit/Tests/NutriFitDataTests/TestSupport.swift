#if canImport(SwiftData)
import Foundation
import SwiftData
@testable import NutriFitData

/// Owns a container for the duration of a test. The container must outlive every
/// context and model object taken from it, so tests keep this value alive.
@MainActor
struct TestStack {
    let container: ModelContainer
    var context: ModelContext { container.mainContext }

    init(location: PersistenceController.StorageLocation = .inMemory) throws {
        container = try PersistenceController.makeContainer(location: location)
    }
}

/// A unique empty directory, removed by the caller.
func makeTemporaryDirectory() throws -> URL {
    let url = FileManager.default.temporaryDirectory
        .appending(path: "NutriFitTests-\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}
#endif
