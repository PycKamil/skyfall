import Foundation

// ---------------------------------------------------------------------------
// ReplyEcho — Skyfall's own voice, back through the microphone
//
// With "Speak replies" on, the microphone hears the reply. "Done — opened
// Safari" must not become the next request, nor a spoken question its answer.
// What was heard while a reply played is compared with that reply; anything
// else is the user talking over it and counts.
// ---------------------------------------------------------------------------

struct ReplyEcho {
    /// A room answers a little later than the speaker stops.
    static let tailMs: Double = 300

    private var words: [String] = []
    private var startedMs: Double = 0
    private var endedMs: Double?

    mutating func started(_ text: String, atMs now: Double) {
        words = Self.tokens(text)
        startedMs = now
        endedMs = nil
    }

    mutating func ended(atMs now: Double) {
        if endedMs == nil { endedMs = now }
    }

    enum Heard: Equatable {
        case user
        case echo
        /// The user said stop while the reply played.
        case stopOverEcho
    }

    func judge(_ text: String, speechBeganMs: Double) -> Heard {
        guard !words.isEmpty, speechBeganMs >= startedMs, speechBeganMs <= (endedMs ?? .infinity) + Self.tailMs,
            !RequestGate.isStop(text)
        else { return .user }
        let heard = Self.tokens(text)
        guard !heard.isEmpty else { return .user }
        if words.first == Self.done, let judged = judgeConfirmation(heard) { return judged }
        if heard.count <= 3 {
            return repeats(heard) ? .echo : .user
        }
        // The recognizer gets some of it wrong.
        var left = words
        var others: [String] = []
        for word in heard {
            if let index = left.firstIndex(where: { Self.same($0, word) }) { left.remove(at: index) } else { others.append(word) }
        }
        guard Double(heard.count - others.count) >= 0.7 * Double(heard.count) else { return .user }
        return RequestGate.isStop(others.joined(separator: " ")) ? .stopOverEcho : .echo
    }

    /// "Done — opened Safari" comes back as "Done. Open Safari." or "Then open
    /// Safari": without the ending it is a request, and would be done again.
    /// nil leaves it to the rules for any reply.
    private func judgeConfirmation(_ heard: [String]) -> Heard? {
        if heard.count > 1, let last = heard.last, RequestGate.isStop(last), !words.contains(last) { return .stopOverEcho }
        // A recognizer for Chinese writes some of the English in Chinese.
        if heard.contains(where: Self.isHan), !words.contains(where: Self.isHan) { return .echo }
        let verb = words.dropFirst().first ?? Self.done
        if heard.count == 1, verb.count >= 5, heard[0].hasSuffix(verb) { return .echo }
        guard Self.likeDone.contains(heard[0]) else { return nil }
        // "Don't" comes as two words.
        let rest = Array(heard.dropFirst(heard.count > 1 && heard[1] == "t" ? 2 : 1))
        guard let first = rest.first else { return nil }
        return Self.same(first, verb) || repeats(rest) ? .echo : nil
    }

    private func repeats(_ heard: [String]) -> Bool {
        words.indices.contains { start in
            words.count - start >= heard.count && zip(words[start...], heard).allSatisfy(Self.same)
        }
    }

    private static let done = "done"
    /// What "Done" was heard as.
    private static let likeDone: Set<String> = [
        done, "don", "dont", "then", "than", "den", "dan", "dawn", "down", "double",
    ]

    /// The same word, maybe without its ending: "open" and "opened".
    private static func same(_ one: String, _ other: String) -> Bool {
        if one == other { return true }
        guard min(one.count, other.count) >= 4 else { return false }
        return one.hasPrefix(other) || other.hasPrefix(one)
    }

    private static func isHan(_ word: String) -> Bool {
        word.unicodeScalars.contains { $0.properties.isIdeographic }
    }

    /// Chinese has no spaces, also not before the English in it.
    private static func tokens(_ text: String) -> [String] {
        RequestGate.tokens(text).flatMap { word -> [String] in
            var parts: [String] = []
            for character in word {
                let part = String(character)
                if let last = parts.last, isHan(last) == isHan(part) { parts[parts.count - 1] += part } else { parts.append(part) }
            }
            return parts
        }
    }
}
