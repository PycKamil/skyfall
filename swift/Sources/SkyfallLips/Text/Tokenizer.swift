import Foundation

struct Tokenizer: Sendable {
    private struct Piece: Sendable {
        let text: String
        let score: Double
        let id: Int
    }

    private let pieces: [String: Piece]
    private let maxPieceLength: Int
    private let minScore: Double

    init(model: URL, dictionary: URL) throws {
        let dictionaryText = try String(contentsOf: dictionary, encoding: .utf8)
        var ids: [String: Int] = [:]
        for (lineIndex, line) in dictionaryText.components(separatedBy: .newlines).enumerated() {
            guard let token = line.split(whereSeparator: \.isWhitespace).first else { continue }
            ids[String(token)] = lineIndex + 4
        }

        let modelData = try Data(contentsOf: model)
        var reader = ProtoReader(bytes: Array(modelData))
        var parsedPieces: [Piece] = []
        var lowest = Double.infinity
        while !reader.isAtEnd {
            let tag = try reader.varint()
            let field = Int(tag >> 3)
            let wire = Int(tag & 7)
            if field == 1 && wire == 2 {
                let bytes = try reader.lengthDelimited()
                var pieceReader = ProtoReader(bytes: Array(bytes))
                var text = ""
                var score: Float = 0
                var type: UInt64 = 1
                while !pieceReader.isAtEnd {
                    let pieceTag = try pieceReader.varint()
                    let pieceField = Int(pieceTag >> 3)
                    let pieceWire = Int(pieceTag & 7)
                    switch (pieceField, pieceWire) {
                    case (1, 2):
                        text = String(decoding: try pieceReader.lengthDelimited(), as: UTF8.self)
                    case (2, 5):
                        score = Float(bitPattern: try pieceReader.fixed32())
                    case (3, 0):
                        type = try pieceReader.varint()
                    default:
                        try pieceReader.skip(wire: pieceWire)
                    }
                }
                if type == 1 && !text.isEmpty {
                    let value = Double(score)
                    if value < lowest { lowest = value }
                    if let id = ids[text] {
                        parsedPieces.append(Piece(text: text, score: value, id: id))
                    }
                }
            } else {
                try reader.skip(wire: wire)
            }
        }
        guard !parsedPieces.isEmpty, lowest.isFinite else {
            throw TokenizerError.invalidModel
        }
        var map: [String: Piece] = [:]
        var longest = 0
        for piece in parsedPieces {
            map[piece.text] = piece
            longest = max(longest, piece.text.count)
        }
        pieces = map
        maxPieceLength = longest
        minScore = lowest
    }

    func encode(_ text: String) -> [Int] {
        let lower = text.lowercased()
        var cleaned = String.UnicodeScalarView()
        for scalar in lower.unicodeScalars {
            if (scalar.value >= 97 && scalar.value <= 122) || scalar == "'" || scalar == " " {
                cleaned.append(scalar)
            } else {
                cleaned.append(" ")
            }
        }
        let words = String(cleaned).split(separator: " ", omittingEmptySubsequences: true)
        guard !words.isEmpty else { return [] }
        let prepared = words.map { "\u{2581}" + $0 }.joined()
        let chars = Array(prepared)
        let n = chars.count

        var best = [Double](repeating: -Double.infinity, count: n + 1)
        var previous = [Int](repeating: -1, count: n + 1)
        var chosen = [Int](repeating: 3, count: n + 1)
        best[0] = 0

        for i in 0..<n {
            let base = best[i]
            let limit = min(maxPieceLength, n - i)
            if limit >= 1 {
                for length in 1...limit {
                    let candidateText = String(chars[i..<(i + length)])
                    guard let piece = pieces[candidateText] else { continue }
                    let candidate = base + piece.score
                    if candidate > best[i + length] {
                        best[i + length] = candidate
                        previous[i + length] = i
                        chosen[i + length] = piece.id
                    }
                }
            }
            let unknown = base + minScore - 10.0
            if unknown > best[i + 1] {
                best[i + 1] = unknown
                previous[i + 1] = i
                chosen[i + 1] = 3
            }
        }

        var result: [Int] = []
        var position = n
        while position > 0 {
            result.append(chosen[position])
            position = previous[position]
        }
        result.reverse()
        return result
    }
}

private enum TokenizerError: Error, LocalizedError {
    case invalidModel
    case invalidWireType(Int)
    case truncated

    var errorDescription: String? {
        switch self {
        case .invalidModel: return "model has no usable pieces"
        case .invalidWireType(let wire): return "unsupported protobuf wire type \(wire)"
        case .truncated: return "truncated protobuf"
        }
    }
}

private struct ProtoReader {
    let bytes: [UInt8]
    var index = 0

    var isAtEnd: Bool { index >= bytes.count }

    mutating func varint() throws -> UInt64 {
        var value: UInt64 = 0
        var shift: UInt64 = 0
        while true {
            guard index < bytes.count else { throw TokenizerError.truncated }
            let byte = bytes[index]
            index += 1
            value |= UInt64(byte & 0x7F) << shift
            if byte & 0x80 == 0 { return value }
            shift += 7
            if shift >= 64 { throw TokenizerError.truncated }
        }
    }

    mutating func fixed32() throws -> UInt32 {
        guard index + 4 <= bytes.count else { throw TokenizerError.truncated }
        let v = UInt32(bytes[index])
            | (UInt32(bytes[index + 1]) << 8)
            | (UInt32(bytes[index + 2]) << 16)
            | (UInt32(bytes[index + 3]) << 24)
        index += 4
        return v
    }

    mutating func fixed64() throws -> UInt64 {
        guard index + 8 <= bytes.count else { throw TokenizerError.truncated }
        var v: UInt64 = 0
        for i in 0..<8 {
            v |= UInt64(bytes[index + i]) << UInt64(8 * i)
        }
        index += 8
        return v
    }

    mutating func lengthDelimited() throws -> [UInt8] {
        let length = try varint()
        guard length <= UInt64(bytes.count - index) else { throw TokenizerError.truncated }
        let count = Int(length)
        let slice = Array(bytes[index..<(index + count)])
        index += count
        return slice
    }

    mutating func skip(wire: Int) throws {
        switch wire {
        case 0:
            _ = try varint()
        case 1:
            _ = try fixed64()
        case 2:
            _ = try lengthDelimited()
        case 5:
            _ = try fixed32()
        default:
            throw TokenizerError.invalidWireType(wire)
        }
    }
}
