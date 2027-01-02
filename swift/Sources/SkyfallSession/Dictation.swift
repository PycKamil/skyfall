import AppKit
import ApplicationServices
import Foundation
import SkyfallCore

// Dictation: hold a key, talk, let go, and the words are typed where the
// cursor is. The key and the look of it are the app's; here are the sound,
// the words and the spaces around them. `RealSession` has the microphone.

public enum DictationError: Error, Equatable, CustomStringConvertible {
    case busy
    case noMicrophone
    case noSpeechModel
    /// Apple's recognizer writes along with the microphone, not a finished recording.
    case appleSpeech
    case blocked(String)
    case noWords
    case nothingYet
    /// The words are on the clipboard.
    case otherApp
    /// They were said into a password field, and it is no longer there.
    case passwordField
    case microphoneFailed(String)

    public var description: String {
        switch self {
        case .busy: "Skyfall is busy with a request. Dictate when it is done."
        case .noMicrophone: "Skyfall can\u{2019}t use the microphone. Allow it in System Settings › Privacy & Security › Microphone."
        case .noSpeechModel: "The speech model isn\u{2019}t ready. Look in Settings › Models."
        case .appleSpeech: "Dictation doesn\u{2019}t work with Apple\u{2019}s speech model. Choose another one in Settings › Models."
        case .blocked(let app): "Skyfall is set to never act in \(app). You can change that in Settings › Actions."
        case .noWords: "I didn\u{2019}t hear any words."
        case .nothingYet: "There is no dictation to type yet."
        case .otherApp: "Another app came to the front. Your words are copied: press \u{2318}V."
        case .passwordField: "The password field is no longer in front. Nothing was typed or copied."
        case .microphoneFailed(let why): "microphone failed to start (\(why))"
        }
    }
}

/// How the person began, which is also how it ends.
public enum DictationWay: String, Sendable {
    /// While the key is down.
    case hold
    /// Until the key is tapped again.
    case tap
    /// Without a key, until a pause.
    case voice
}

/// What was said, and whether a password field had the keyboard meanwhile. Such
/// words are only ever typed into one: no history, no clipboard, no model.
public struct DictatedText: Equatable, Sendable {
    public let words: String
    public let isPassword: Bool

    public init(words: String, isPassword: Bool = false) {
        (self.words, self.isPassword) = (words, isPassword)
    }
}

/// Chinese and Japanese put no spaces between words. Korean does.
enum DictationSpaces {
    static func join(_ parts: [String]) -> String {
        parts.filter { !$0.isEmpty }.reduce("") { text, part in text + (isNeeded(between: text.last, and: part.first) ? " " : "") + part }
    }

    static func isNeeded(between last: Character?, and next: Character?) -> Bool {
        guard let last, let next else { return false }
        return !last.isWhitespace && !hasNone(last) && !hasNone(next)
    }

    /// Also for their full-width punctuation.
    static func hasNone(_ character: Character) -> Bool {
        character.unicodeScalars.contains {
            $0.properties.isIdeographic || (0x3000...0x30FF).contains($0.value) || (0xFF00...0xFFEF).contains($0.value)
        }
    }
}

/// "Hey Skyfall, dictate", and "stop dictating" at the end.
enum DictationCommand {
    /// What was said after the command, "" when nothing was; nil when `text` is something else.
    static func words(in text: String) -> String? {
        let said = afterWakePhrase(text, nameAlone: true) ?? text
        let command = #/^\W*(?:please\s+)?(?:dictate|(?:start|begin|take)\s+(?:a\s+)?dictat(?:ion|ing)|dictation(?=\W*$))(?!\w)\W*/#
            .ignoresCase()
        guard let match = said.prefixMatch(of: command) else { return nil }
        let words = said[match.range.upperBound...]
        return words.prefix(1).uppercased() + words.dropFirst()
    }

    /// `text` without "stop dictating" at its end; nil when it does not end so.
    static func withoutEnd(_ text: String) -> String? {
        let end = #/(?:^|\W+)(?:(?:hey\W+)?sky\s?fall\W+)?(?:stop|end|finish)\s+(?:the\s+)?dictat(?:ion|ing)\W*$/#.ignoresCase()
        guard let match = text.firstMatch(of: end) else { return nil }
        return String(text[..<match.range.lowerBound])
    }
}

/// How long a pause is that ends a dictation nobody holds a key for.
public enum DictationWait: String, CaseIterable, Sendable {
    case short, normal, long

    var ms: Double {
        switch self {
        case .short: 500
        case .normal: 1500
        case .long: 3000
        }
    }
}

/// Tells that the person is done: the voice has stopped for a moment. Where it
/// does not stand out from the room, the words no longer change.
struct DictationPause {
    enum Step { case talking, ending, over }

    /// Longer before the first word. The bar says so before the end.
    static let beforeWords = 8000.0, warning = 700.0
    /// At least, when only the words tell: they come a few at a time.
    static let inNoise = 1000.0
    /// Sound without new words counts this long: a word that has begun, but not a passing car.
    static let wordless = 2000.0
    private let afterWords: Double
    private var words: String
    private var changedMs: Double

    init(after words: String = "", wait: DictationWait = .normal, nowMs: Double) {
        afterWords = wait.ms
        self.words = Self.letters(words)
        changedMs = nowMs
    }

    private static func letters(_ text: String) -> String { text.lowercased().filter { $0.isLetter || $0.isNumber } }

    /// `nowMs` is when the sound was taken, not when a slow model was done with
    /// it. `quietMs` is from `DictationAudio.quietMs`.
    mutating func step(_ heard: String?, quietMs: Double? = nil, nowMs: Double) -> Step {
        if let heard {
            if DictationCommand.withoutEnd(heard) != nil { return .over }
            let letters = Self.letters(heard)
            if letters != words { (words, changedMs) = (letters, nowMs) }
        }
        let spokeMs = quietMs.map { min(nowMs - $0, changedMs + Self.wordless) }
        let left = if words.isEmpty {
            Self.beforeWords - (nowMs - max(changedMs, spokeMs ?? changedMs))
        } else if let spokeMs {
            // The words may come well after the voice: that is no reason to wait longer.
            afterWords - (nowMs - spokeMs)
        } else {
            max(afterWords, Self.inNoise) - (nowMs - changedMs)
        }
        if left <= 0 { return .over }
        // A short pause would make the bar flicker.
        return left <= Self.warning && (words.isEmpty || afterWords > Self.warning) ? .ending : .talking
    }
}

enum DictationAudio {
    static let rate = 16_000

    /// False for a key held in a silent room: some models make up words for that.
    static func hasSound(_ samples: [Float]) -> Bool {
        let window = rate / 10
        return stride(from: 0, to: samples.count, by: window).contains {
            level(samples[$0..<min($0 + window, samples.count)]) > 0.0015
        }
    }

    /// How long it has been quiet at the end. Nil when nothing in the last
    /// seconds stands out from the noise of the room.
    static func quietMs(_ samples: [Float]) -> Double? {
        let window = rate / 10, recent = samples.suffix(rate * 4)
        let ends = Array(stride(from: recent.endIndex, through: recent.startIndex + window, by: -window))
        let levels = ends.map { level(recent[$0 - window..<$0]) }
        guard let quietest = levels.min(), let loud = levels.firstIndex(where: { $0 > max(quietest * 3, 0.0015) }) else { return nil }
        return Double(loud) * 100
    }

    /// True when a voice stands out after the first `count` samples, from the
    /// noise of the room just before and since.
    static func goesOn(after count: Int, in samples: [Float]) -> Bool {
        let window = rate / 10
        guard samples.count - window >= count else { return false }
        func levels(_ range: Range<Int>) -> [Float] {
            stride(from: range.upperBound, through: range.lowerBound + window, by: -window).map { level(samples[$0 - window..<$0]) }
        }
        let since = levels(count..<samples.count)
        guard let quietest = (levels(max(0, count - rate * 3 / 2)..<count) + since).min() else { return false }
        return since.contains { $0 > max(quietest * 3, 0.0015) }
    }

    /// Models lose words in long recordings. So a long one is cut, each time
    /// at the quietest place near the end.
    static func pieces(_ samples: [Float], longest: Int = 25 * rate) -> [[Float]] {
        var pieces: [[Float]] = [], start = 0
        let window = rate / 5
        while samples.count - start > longest {
            let end = start + longest
            let quietest = stride(from: end - longest * 2 / 5, to: end - window, by: window / 4).min {
                level(samples[$0..<$0 + window]) < level(samples[$1..<$1 + window])
            } ?? end - window
            let cut = quietest + window / 2
            pieces.append(Array(samples[start..<cut]))
            start = cut
        }
        pieces.append(Array(samples[start...]))
        return pieces
    }

    private static func level(_ samples: ArraySlice<Float>) -> Float {
        guard !samples.isEmpty else { return 0 }
        return (samples.reduce(0) { $0 + $1 * $1 } / Float(samples.count)).squareRoot()
    }
}

/// The words so far, to show while the person still talks. What is typed comes
/// from the whole recording, so a word here may still change.
struct LiveDictation {
    /// Where the sound begins that still has to be written down again.
    private(set) var start = 0
    private var settled: [String]
    /// Where the sound ended that was written down last.
    private(set) var last = 0
    private let longest: Int

    /// `words` were said before the recording.
    init(after words: String = "", longest: Int = 12 * DictationAudio.rate) {
        settled = [words]
        self.longest = longest
    }

    /// `samples` are those from `start` on. Nil when there is nothing new to show.
    mutating func words(in samples: [Float], transcribe: ([Float]) async throws -> String) async throws -> String? {
        // A shorter bit more is not a word.
        guard samples.count >= DictationAudio.rate / 2, start + samples.count >= last + DictationAudio.rate / 4,
            DictationAudio.hasSound(samples)
        else { return nil }
        last = start + samples.count
        let pieces = DictationAudio.pieces(samples, longest: longest)
        // All but the last piece stay as they are, so a long dictation costs no more than a short one.
        for piece in pieces.dropLast() {
            settled.append(try await transcribe(piece))
            start += piece.count
        }
        let words = DictationSpaces.join(settled + [try await transcribe(pieces[pieces.count - 1])])
        return words.isEmpty ? nil : words
    }
}

/// What is just before the cursor.
enum BeforeCursor: Equatable {
    case nothing
    case text(Character)
    /// A password gets exactly the words, without a space.
    case password
    /// Many apps do not say.
    case unknown

    /// `text` with the space it needs. It never has a line break: in a chat or
    /// a terminal that would send it.
    func fit(_ text: String) -> String {
        let words = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        // The next sentence must not stick to this one.
        if self == .unknown, let last = words.last, !DictationSpaces.hasNone(last) { return words + " " }
        return gap(before: words) + words
    }

    /// The space between the text that is there and `words`.
    func gap(before words: String) -> String {
        guard case .text(let last) = self, !"([{\"'\u{201C}\u{2018}/@#".contains(last) else { return "" }
        return DictationSpaces.isNeeded(between: last, and: words.first) ? " " : ""
    }

    static func read(pid: pid_t) -> BeforeCursor {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.2)
        guard let focused = copy(app, kAXFocusedUIElementAttribute), CFGetTypeID(focused) == AXUIElementGetTypeID()
        else { return .unknown }
        let field = focused as! AXUIElement
        AXUIElementSetMessagingTimeout(field, 0.2)
        if copy(field, kAXSubroleAttribute) as? String == kAXSecureTextFieldSubrole { return .password }
        guard let value = copy(field, kAXSelectedTextRangeAttribute), CFGetTypeID(value) == AXValueGetTypeID()
        else { return .unknown }
        var range = CFRange()
        guard AXValueGetValue(value as! AXValue, .cfRange, &range), range.location >= 0 else { return .unknown }
        if range.location == 0 {
            // Some web fields always say 0.
            guard let text = copy(field, kAXValueAttribute) as? String else { return .unknown }
            return text.isEmpty || range.length > 0 ? .nothing : .unknown
        }
        var last = CFRange(location: range.location - 1, length: 1)
        guard let wanted = AXValueCreate(.cfRange, &last) else { return .unknown }
        var found: CFTypeRef?
        guard AXUIElementCopyParameterizedAttributeValue(
            field, kAXStringForRangeParameterizedAttribute as CFString, wanted, &found
        ) == .success, let character = (found as? String)?.last else { return .unknown }
        return .text(character)
    }

    private static func copy(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
    }
}

/// Text with paragraphs is pasted: typed line breaks would send a chat message.
@MainActor enum DictationPaste {
    /// Not in a terminal, nor in an editor, which has one: every line would run.
    nonisolated static func isNeeded(for text: String, name: String?, bundleId: String?) -> Bool {
        text.contains(where: \.isNewline) && !isTerminalApp(name, bundleId: bundleId) && !runsCode(name: name, bundleId: bundleId)
    }

    static func paste(_ text: String, to board: NSPasteboard = .general, press: (KeyCombo) -> Void) {
        let before = (board.pasteboardItems ?? []).map { item in
            let copy = NSPasteboardItem()
            for type in item.types { if let data = item.data(forType: type) { copy.setData(data, forType: type) } }
            return copy
        }
        board.clearContents()
        let item = NSPasteboardItem()
        item.setString(text, forType: .string)
        // Clipboard managers leave out what is marked with these.
        for mark in ["org.nspasteboard.TransientType", "org.nspasteboard.AutoGeneratedType"] {
            item.setString("", forType: .init(mark))
        }
        board.writeObjects([item])
        let ours = board.changeCount
        press(KeyCombo(modifiers: ["command"], key: "v"))
        // The app reads it when it gets to the key; then the person has their own back.
        Task {
            try? await Task.sleep(for: .seconds(1))
            guard board.changeCount == ours else { return }
            board.clearContents()
            board.writeObjects(before)
        }
    }
}
