import Foundation

/// The single JSON configuration used for everything NutiFit persists or syncs
/// (recipe content in SwiftData, CloudKit payloads, diary snapshots).
///
/// Default date strategy (Double seconds) round-trips `Date` exactly, so decoded
/// values compare equal to the originals — important for conflict detection.
public enum CoreJSON {
    public static func encode<T: Encodable>(_ value: T) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(value)
    }

    public static func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        try JSONDecoder().decode(type, from: data)
    }
}
