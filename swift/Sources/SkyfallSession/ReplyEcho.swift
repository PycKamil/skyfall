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

    private static func isCJK(_ character: Character) -> Bool {
        guard !character.isASCII, let scalar = character.unicodeScalars.first else { return false }
        switch scalar.value {
        case 0x3040...0x30FF, 0x31F0...0x31FF, 0xFF66...0xFF9F, // kana
             0x1100...0x11FF, 0x3130...0x318F, 0xAC00...0xD7AF: // Hangul
            return true
        default:
            return scalar.properties.isIdeographic
        }
    }

    /// Keep Latin words and number folding intact next to unspaced CJK.
    static func tokens(_ text: String) -> [String] {
        var spaced = text
        if text.contains(where: isCJK) {
            spaced = ""
            for character in text {
                if isCJK(character) {
                    spaced += " \(character) "
                } else {
                    spaced.append(character)
                }
            }
        }
        return RequestGate.tokens(spaced)
    }

    private static let stopPhrases = RequestGate.stopPhrases
        + Language.all.flatMap { $0.answers.stop }.map(tokens)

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
        if repeatsInOrder(heard) { return .echo }
        // Remove a whole interruption, even if it shares a character with
        // the reply. Everything else must come from the reply, in order.
        for index in heard.indices {
            for phrase in Self.stopPhrases where heard[index...].starts(with: phrase) {
                var rest = heard
                rest.removeSubrange(index..<(index + phrase.count))
                if repeatsInOrder(rest) { return .stopOverEcho }
            }
        }
        guard heard.count > 3, !text.contains(where: Self.isCJK) else { return .user }
        // The recognizer gets some of it wrong.
        var left = words
        var others: [String] = []
        for word in heard {
            if let index = left.firstIndex(of: word) { left.remove(at: index) } else { others.append(word) }
        }
        guard Double(heard.count - others.count) >= 0.7 * Double(heard.count) else { return .user }
        return RequestGate.isStop(others.joined(separator: " ")) ? .user : .echo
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
