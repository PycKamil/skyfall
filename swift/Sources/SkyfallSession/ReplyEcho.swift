import Foundation
import SkyfallCore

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

    private static func isChinese(_ character: Character) -> Bool {
        !character.isASCII && character.unicodeScalars.contains(where: \.properties.isIdeographic)
    }

    /// Split Chinese characters apart while keeping Latin words and number
    /// folding intact next to unspaced text.
    static func tokens(_ text: String) -> [String] {
        guard text.contains(where: isChinese) else { return RequestGate.tokens(text) }
        var spaced = ""
        for character in text {
            if isChinese(character) {
                spaced += " \(character) "
            } else {
                spaced.append(character)
            }
        }
        return RequestGate.tokens(spaced)
    }

    /// Longest phrases first so a negated multi-character stop ("不要暂停") is
    /// skipped as a whole rather than re-matched via a shorter inner stop.
    private static let chineseStopPhrases: [[String]] = {
        let chineseStops = Language.all
            .flatMap { $0.answers.stop }
            .filter { !$0.isEmpty && $0.allSatisfy(isChinese) }
            .map(tokens)
        var seen: Set<[String]> = []
        var combined: [[String]] = []
        for phrase in chineseStops + RequestGate.stopPhrases where !phrase.isEmpty && seen.insert(phrase).inserted {
            combined.append(phrase)
        }
        return combined.sorted {
            if $0.count != $1.count { return $0.count > $1.count }
            return $0.lexicographicallyPrecedes($1)
        }
    }()

    private static func isNegated(_ heard: [String], at index: Int) -> Bool {
        if index >= 2 {
            let pair = Array(heard[(index - 2)..<index])
            if pair == ["don", "t"] || pair == ["do", "not"] { return true }
            if pair == ["不", "要"] {
                return !(index >= 3 && heard[index - 3] == "要")
            }
        }
        if index >= 1 {
            let prev = heard[index - 1]
            if prev == "不" || prev == "别" || prev == "別" || prev == "not" { return true }
        }
        return false
    }

    private var words: [String] = []
    private var hasChinese = false
    private var startedMs: Double = 0
    private var endedMs: Double?

    mutating func started(_ text: String, atMs now: Double) {
        hasChinese = text.contains(where: Self.isChinese)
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
        let heardHasChinese = text.contains(where: Self.isChinese)
        if !hasChinese && !heardHasChinese {
            let heard = RequestGate.tokens(text)
            guard !heard.isEmpty else { return .user }
            if heard.count <= 3 {
                let repeats = words.indices.contains { words[$0...].starts(with: heard) }
                return repeats ? .echo : .user
            }
            // The recognizer gets some of it wrong.
            var left = words
            var others: [String] = []
            for word in heard {
                if let index = left.firstIndex(of: word) { left.remove(at: index) } else { others.append(word) }
            }
            guard Double(heard.count - others.count) >= 0.7 * Double(heard.count) else { return .user }
            return RequestGate.isStop(others.joined(separator: " ")) ? .stopOverEcho : .echo
        }

        let heard = Self.tokens(text)
        guard !heard.isEmpty else { return .user }
        if repeatsInOrder(heard) { return .echo }
        var negatedEnd = 0
        for index in heard.indices {
            if index < negatedEnd { continue }
            for phrase in Self.chineseStopPhrases where heard[index...].starts(with: phrase) {
                if Self.isNegated(heard, at: index) {
                    negatedEnd = max(negatedEnd, index + phrase.count)
                    break
                }
                var rest = heard
                rest.removeSubrange(index..<(index + phrase.count))
                if repeatsInOrder(rest) { return .stopOverEcho }
            }
        }
        return .user
    }

    /// ASR can skip parts of a reply. Require the remaining characters in
    /// order, keeping short fragments contiguous. A new character (e.g. 不
    /// in a negation) can change the request and must not be voted away.
    private func repeatsInOrder(_ heard: [String]) -> Bool {
        guard !heard.isEmpty else { return false }
        if heard.count <= 3 {
            return words.indices.contains { words[$0...].starts(with: heard) }
        }
        var remaining = words[...]
        for token in heard {
            guard let index = remaining.firstIndex(of: token) else { return false }
            remaining = remaining[(index + 1)...]
        }
        return true
    }
}
