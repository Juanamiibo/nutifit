import Foundation

public enum InflateError: Error, Equatable {
    case unexpectedEndOfData
    case invalidBlockType
    case invalidStoredBlockLength
    case invalidHuffmanCode
    case invalidDistance
    case outputTooLarge
}

/// A compact, pure-Swift DEFLATE decoder (RFC 1951) used to read DOCX files.
///
/// Apple's Compression framework could do this on iOS, but a portable
/// implementation keeps document import testable on every platform.
/// The structure follows Mark Adler's reference decoder "puff": canonical Huffman
/// tables described by code-length counts, decoded one bit at a time.
public struct Inflate {

    /// Decompresses raw DEFLATE data (no zlib/gzip header).
    /// - Parameter limit: maximum output size, protects against zip bombs.
    public static func decompress(_ input: [UInt8], limit: Int = 64 * 1024 * 1024) throws -> [UInt8] {
        var state = Inflate(input: input, limit: limit)
        try state.run()
        return state.output
    }

    private let input: [UInt8]
    private let limit: Int
    private var position = 0
    private var bitBuffer = 0
    private var bitCount = 0
    private var output: [UInt8] = []

    private init(input: [UInt8], limit: Int) {
        self.input = input
        self.limit = limit
        output.reserveCapacity(min(limit, input.count * 4))
    }

    // MARK: Bits

    private mutating func bits(_ need: Int) throws -> Int {
        var value = bitBuffer
        while bitCount < need {
            guard position < input.count else { throw InflateError.unexpectedEndOfData }
            value |= Int(input[position]) << bitCount
            position += 1
            bitCount += 8
        }
        bitBuffer = value >> need
        bitCount -= need
        return value & ((1 << need) - 1)
    }

    // MARK: Huffman

    private struct Huffman {
        var counts = [Int](repeating: 0, count: 16)
        var symbols: [Int]

        init(lengths: [Int]) {
            symbols = [Int](repeating: 0, count: lengths.count)
            for length in lengths { counts[length] += 1 }
            var offsets = [Int](repeating: 0, count: 16)
            for len in 1..<15 { offsets[len + 1] = offsets[len] + counts[len] }
            for (symbol, length) in lengths.enumerated() where length != 0 {
                symbols[offsets[length]] = symbol
                offsets[length] += 1
            }
        }
    }

    private mutating func decode(_ huffman: Huffman) throws -> Int {
        var code = 0, first = 0, index = 0
        for len in 1...15 {
            code |= try bits(1)
            let count = huffman.counts[len]
            if code - count < first {
                return huffman.symbols[index + (code - first)]
            }
            index += count
            first += count
            first <<= 1
            code <<= 1
        }
        throw InflateError.invalidHuffmanCode
    }

    // MARK: Blocks

    private static let lengthBase = [3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31, 35, 43, 51, 59, 67, 83, 99, 115, 131, 163, 195, 227, 258]
    private static let lengthExtra = [0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 0]
    private static let distanceBase = [1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193, 257, 385, 513, 769, 1025, 1537, 2049, 3073, 4097, 6145, 8193, 12289, 16385, 24577]
    private static let distanceExtra = [0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8, 9, 9, 10, 10, 11, 11, 12, 12, 13, 13]
    private static let codeLengthOrder = [16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15]

    private static let fixedTables: (Huffman, Huffman) = {
        var lengths = [Int](repeating: 0, count: 288)
        for i in 0..<144 { lengths[i] = 8 }
        for i in 144..<256 { lengths[i] = 9 }
        for i in 256..<280 { lengths[i] = 7 }
        for i in 280..<288 { lengths[i] = 8 }
        return (Huffman(lengths: lengths), Huffman(lengths: [Int](repeating: 5, count: 30)))
    }()

    private mutating func run() throws {
        var last = 0
        repeat {
            last = try bits(1)
            switch try bits(2) {
            case 0: try storedBlock()
            case 1: try codes(Self.fixedTables.0, Self.fixedTables.1)
            case 2:
                let tables = try dynamicTables()
                try codes(tables.0, tables.1)
            default: throw InflateError.invalidBlockType
            }
        } while last == 0
    }

    private mutating func storedBlock() throws {
        bitBuffer = 0
        bitCount = 0
        guard position + 4 <= input.count else { throw InflateError.unexpectedEndOfData }
        let length = Int(input[position]) | Int(input[position + 1]) << 8
        let complement = Int(input[position + 2]) | Int(input[position + 3]) << 8
        position += 4
        guard length == (~complement & 0xFFFF) else { throw InflateError.invalidStoredBlockLength }
        guard position + length <= input.count else { throw InflateError.unexpectedEndOfData }
        guard output.count + length <= limit else { throw InflateError.outputTooLarge }
        output.append(contentsOf: input[position..<(position + length)])
        position += length
    }

    private mutating func dynamicTables() throws -> (Huffman, Huffman) {
        let literalCount = (try bits(5)) + 257
        let distanceCount = (try bits(5)) + 1
        let codeCount = (try bits(4)) + 4
        guard literalCount <= 286, distanceCount <= 30 else { throw InflateError.invalidHuffmanCode }

        var codeLengths = [Int](repeating: 0, count: 19)
        for i in 0..<codeCount { codeLengths[Self.codeLengthOrder[i]] = try bits(3) }
        let codeLengthTable = Huffman(lengths: codeLengths)

        var lengths: [Int] = []
        lengths.reserveCapacity(literalCount + distanceCount)
        while lengths.count < literalCount + distanceCount {
            let symbol = try decode(codeLengthTable)
            switch symbol {
            case 0..<16:
                lengths.append(symbol)
            case 16:
                guard let previous = lengths.last else { throw InflateError.invalidHuffmanCode }
                let extra = try bits(2)
                lengths.append(contentsOf: repeatElement(previous, count: 3 + extra))
            case 17:
                let extra = try bits(3)
                lengths.append(contentsOf: repeatElement(0, count: 3 + extra))
            case 18:
                let extra = try bits(7)
                lengths.append(contentsOf: repeatElement(0, count: 11 + extra))
            default:
                throw InflateError.invalidHuffmanCode
            }
        }
        guard lengths.count == literalCount + distanceCount, lengths[256] != 0 else { throw InflateError.invalidHuffmanCode }
        return (Huffman(lengths: Array(lengths[0..<literalCount])), Huffman(lengths: Array(lengths[literalCount...])))
    }

    private mutating func codes(_ literals: Huffman, _ distances: Huffman) throws {
        while true {
            let symbol = try decode(literals)
            if symbol < 256 {
                guard output.count < limit else { throw InflateError.outputTooLarge }
                output.append(UInt8(symbol))
            } else if symbol == 256 {
                return
            } else {
                let lengthIndex = symbol - 257
                guard lengthIndex < Self.lengthBase.count else { throw InflateError.invalidHuffmanCode }
                let lengthExtraBits = try bits(Self.lengthExtra[lengthIndex])
                let length = Self.lengthBase[lengthIndex] + lengthExtraBits
                let distanceSymbol = try decode(distances)
                guard distanceSymbol < Self.distanceBase.count else { throw InflateError.invalidDistance }
                let distanceExtraBits = try bits(Self.distanceExtra[distanceSymbol])
                let distance = Self.distanceBase[distanceSymbol] + distanceExtraBits
                guard distance <= output.count else { throw InflateError.invalidDistance }
                guard output.count + length <= limit else { throw InflateError.outputTooLarge }
                // Copy byte by byte: source and destination may overlap (run-length encoding).
                let start = output.count - distance
                for i in 0..<length { output.append(output[start + i]) }
            }
        }
    }
}
