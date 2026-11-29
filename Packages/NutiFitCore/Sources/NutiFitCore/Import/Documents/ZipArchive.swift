import Foundation

public enum ZipArchiveError: Error, Equatable {
    case notAZipFile
    case unsupportedZip64
    case corruptEntry(String)
    case unsupportedCompression(method: Int)
    case entryNotFound(String)
}

/// Read-only ZIP reader for small archives such as DOCX files.
/// Supports "stored" and "deflate" entries via the central directory.
public struct ZipArchive {

    public struct Entry: Sendable {
        public let path: String
        let compressionMethod: Int
        let compressedSize: Int
        let uncompressedSize: Int
        let localHeaderOffset: Int
    }

    private let bytes: [UInt8]
    public let entries: [Entry]

    public init(data: Data) throws {
        self.bytes = [UInt8](data)
        self.entries = try ZipArchive.readCentralDirectory(bytes)
    }

    public func entry(_ path: String) -> Entry? {
        entries.first { $0.path == path }
    }

    public func contents(of path: String) throws -> Data {
        guard let entry = entry(path) else { throw ZipArchiveError.entryNotFound(path) }
        return try contents(of: entry)
    }

    public func contents(of entry: Entry) throws -> Data {
        let offset = entry.localHeaderOffset
        guard offset + 30 <= bytes.count, ZipArchive.uint32(bytes, offset) == 0x04034b50 else {
            throw ZipArchiveError.corruptEntry(entry.path)
        }
        let nameLength = ZipArchive.uint16(bytes, offset + 26)
        let extraLength = ZipArchive.uint16(bytes, offset + 28)
        let start = offset + 30 + nameLength + extraLength
        let end = start + entry.compressedSize
        guard end <= bytes.count else { throw ZipArchiveError.corruptEntry(entry.path) }
        let slice = Array(bytes[start..<end])
        switch entry.compressionMethod {
        case 0:
            return Data(slice)
        case 8:
            let limit = max(entry.uncompressedSize, 1) * 2 + 1024
            return Data(try Inflate.decompress(slice, limit: min(limit, 256 * 1024 * 1024)))
        default:
            throw ZipArchiveError.unsupportedCompression(method: entry.compressionMethod)
        }
    }

    // MARK: - Parsing

    private static func readCentralDirectory(_ bytes: [UInt8]) throws -> [Entry] {
        // End of central directory record: signature 0x06054b50, at most 64 KiB comment.
        guard bytes.count >= 22 else { throw ZipArchiveError.notAZipFile }
        var eocd = -1
        let lowest = max(0, bytes.count - 22 - 65_535)
        var i = bytes.count - 22
        while i >= lowest {
            if uint32(bytes, i) == 0x06054b50 { eocd = i; break }
            i -= 1
        }
        guard eocd >= 0 else { throw ZipArchiveError.notAZipFile }

        let entryCount = uint16(bytes, eocd + 10)
        let directorySize = uint32(bytes, eocd + 12)
        let directoryOffset = uint32(bytes, eocd + 16)
        if entryCount == 0xFFFF || directoryOffset == 0xFFFF_FFFF { throw ZipArchiveError.unsupportedZip64 }
        guard directoryOffset + directorySize <= bytes.count else { throw ZipArchiveError.notAZipFile }

        var entries: [Entry] = []
        var offset = directoryOffset
        for _ in 0..<entryCount {
            guard offset + 46 <= bytes.count, uint32(bytes, offset) == 0x02014b50 else {
                throw ZipArchiveError.notAZipFile
            }
            let method = uint16(bytes, offset + 10)
            let compressed = uint32(bytes, offset + 20)
            let uncompressed = uint32(bytes, offset + 24)
            let nameLength = uint16(bytes, offset + 28)
            let extraLength = uint16(bytes, offset + 30)
            let commentLength = uint16(bytes, offset + 32)
            let localOffset = uint32(bytes, offset + 42)
            guard offset + 46 + nameLength <= bytes.count else { throw ZipArchiveError.notAZipFile }
            let nameBytes = bytes[(offset + 46)..<(offset + 46 + nameLength)]
            let name = String(decoding: nameBytes, as: UTF8.self)
            if compressed == 0xFFFF_FFFF || localOffset == 0xFFFF_FFFF { throw ZipArchiveError.unsupportedZip64 }
            entries.append(Entry(path: name, compressionMethod: method, compressedSize: compressed,
                                 uncompressedSize: uncompressed, localHeaderOffset: localOffset))
            offset += 46 + nameLength + extraLength + commentLength
        }
        return entries
    }

    private static func uint16(_ b: [UInt8], _ o: Int) -> Int {
        Int(b[o]) | Int(b[o + 1]) << 8
    }

    private static func uint32(_ b: [UInt8], _ o: Int) -> Int {
        Int(b[o]) | Int(b[o + 1]) << 8 | Int(b[o + 2]) << 16 | Int(b[o + 3]) << 24
    }
}
