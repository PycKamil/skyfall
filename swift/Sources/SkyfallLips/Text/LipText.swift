import Foundation

/// Many words look the same on the lips. The reader gives its best few readings; this takes the one
/// that reads most like a request, and writes the names of apps the way they are written.
enum LipText {
    private static let commands: Set<String> = [
        "open", "close", "quit", "launch", "start", "switch", "go", "show", "hide", "search", "find", "look", "scroll",
        "click", "press", "tap", "select", "type", "write", "send", "reply", "create", "make", "set", "turn", "play",
        "pause", "stop", "save", "delete", "copy", "paste", "undo", "next", "read",
    ]
    private static let appVerbs: Set<String> = ["open", "close", "quit", "launch", "hide"]

    /// `readings` come best first. A later one wins only when it says more a request does.
    static func best(of readings: [String], apps: [String]) -> String {
        let names = Dictionary(
            apps.filter { !$0.contains(" ") }.map { ($0.lowercased(), $0) }, uniquingKeysWith: { first, _ in first }
        )
        var best = "", bestScore = Int.min
        for (rank, reading) in readings.enumerated() {
            let (text, namesApp) = withAppName(reading, names: names)
            let first = text.split(separator: " ").first.map { $0.lowercased() } ?? ""
            let score = (commands.contains(first) ? 4 : 0) + (namesApp ? 4 : 0) - rank
            if score > bestScore { (best, bestScore) = (text, score) }
        }
        return best
    }

    /// "open savari search for notes" -> "open Safari and search for notes".
    private static func withAppName(_ reading: String, names: [String: String]) -> (text: String, namesApp: Bool) {
        var words = reading.split(separator: " ").map(String.init)
        guard let verb = words.first?.lowercased(), appVerbs.contains(verb), words.count > 1 else { return (reading, false) }
        let said = words[1].lowercased()
        guard let name = names[said] ?? closest(to: said, names: names) else { return (reading, false) }
        words[1] = name
        if words.count > 3, commands.contains(words[2].lowercased()) { words.insert("and", at: 2) }
        return (words.joined(separator: " "), true)
    }

    /// One letter off, in a word long enough for that to mean something, and only one app it can be.
    private static func closest(to said: String, names: [String: String]) -> String? {
        guard said.count >= 5 else { return nil }
        let near = names.filter { $0.key.count >= 5 && $0.key.first == said.first && oneLetterOff($0.key, said) }
        return near.count == 1 ? near.first?.value : nil
    }

    private static func oneLetterOff(_ a: String, _ b: String) -> Bool {
        let (short, long) = a.count <= b.count ? (Array(a), Array(b)) : (Array(b), Array(a))
        guard long.count - short.count <= 1 else { return false }
        var at = 0
        while at < short.count, short[at] == long[at] { at += 1 }
        return short.count == long.count
            ? short.dropFirst(at + 1) == long.dropFirst(at + 1)
            : short.dropFirst(at) == long.dropFirst(at + 1)
    }
}
