import Foundation

struct Vocab: Sendable {
    let symbols: [String]

    init(symbols: [String]) {
        self.symbols = symbols
    }

    init(contentsOf url: URL) throws {
        let data = try String(contentsOf: url, encoding: .utf8)
        // vocab.txt is one symbol per line in id order.
        // Keep empty last line out if file ends with newline.
        var lines: [String] = []
        lines.reserveCapacity(1024)
        var current = ""
        current.reserveCapacity(32)
        for ch in data {
            if ch == "\n" {
                if !current.isEmpty && current.last == "\r" {
                    current.removeLast()
                }
                lines.append(current)
                current.removeAll(keepingCapacity: true)
            } else {
                current.append(ch)
            }
        }
        if !current.isEmpty {
            if current.last == "\r" { current.removeLast() }
            lines.append(current)
        }
        // If the file ended with a trailing newline, the split above adds an empty string.
        if let last = lines.last, last.isEmpty {
            lines.removeLast()
        }
        self.symbols = lines
    }

    func decode(tokens: [Int]) -> String {
        var pieces: [String] = []
        pieces.reserveCapacity(tokens.count)
        for token in tokens {
            if token == 0 || token == 1 || token == 2 { continue } // BOS, PAD, EOS
            guard token >= 0 && token < symbols.count else { continue }
            pieces.append(symbols[token])
        }
        let joined = pieces.joined()
        let spaced = joined.replacingOccurrences(of: "\u{2581}", with: " ")
        return spaced.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }
}
