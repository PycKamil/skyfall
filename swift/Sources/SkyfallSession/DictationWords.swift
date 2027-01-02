import Foundation

/// Names and words the speech model gets wrong, and how to write them.
public struct DictationWords: Codable, Equatable, Sendable {
    public struct Entry: Codable, Equatable, Identifiable, Sendable {
        public var id = UUID()
        /// One or more ways it is heard, with commas. Empty: only the capitals are wrong.
        public var heard = ""
        public var write = ""

        public init(heard: String = "", write: String = "") { (self.heard, self.write) = (heard, write) }
    }

    public static let defaultsKey = "skyfall.dictationWords"
    public var entries: [Entry]

    public init(_ entries: [Entry] = []) { self.entries = entries }

    public static func saved(in defaults: UserDefaults = .standard) -> DictationWords {
        defaults.data(forKey: defaultsKey).flatMap { try? JSONDecoder().decode(Self.self, from: $0) } ?? .init()
    }

    public func save(in defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(self) { defaults.set(data, forKey: Self.defaultsKey) }
    }

    /// `text` with the person's own spellings. Whole words only, in any capitals.
    public func fix(_ text: String) -> String {
        var spellings: [String: String] = [:]
        for entry in entries {
            let write = entry.write.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !write.isEmpty else { continue }
            let heard = entry.heard.split(separator: ",").map { Self.key(String($0)) }.filter { !$0.isEmpty }
            for key in heard.isEmpty ? [Self.key(write)] : heard where spellings[key] == nil { spellings[key] = write }
        }
        // The longest first, and all at once: what was written is not changed again.
        let patterns = spellings.keys.sorted { ($0.count, $0) > ($1.count, $1) }.map { key in
            let words = key.split(separator: " ").map { NSRegularExpression.escapedPattern(for: String($0)) }
            return Self.edge(key.first, "(?<![\\p{L}\\p{N}])") + words.joined(separator: "\\s+") + Self.edge(key.last, "(?![\\p{L}\\p{N}])")
        }
        guard !patterns.isEmpty,
            let search = try? NSRegularExpression(pattern: patterns.joined(separator: "|"), options: .caseInsensitive)
        else { return text }
        var fixed = text
        for match in search.matches(in: text, range: NSRange(text.startIndex..., in: text)).reversed() {
            guard let range = Range(match.range, in: text), let write = spellings[Self.key(String(text[range]))] else { continue }
            fixed = fixed.replacingCharacters(in: Range(match.range, in: fixed) ?? range, with: write)
        }
        return fixed
    }

    private static func key(_ text: String) -> String {
        text.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// Chinese, Japanese and Korean have no spaces to tell a whole word by.
    private static func edge(_ character: Character?, _ pattern: String) -> String {
        guard let scalar = character?.unicodeScalars.first, scalar.value < 0x2E80, scalar.properties.isAlphabetic || scalar.properties.numericType != nil
        else { return "" }
        return pattern
    }
}
