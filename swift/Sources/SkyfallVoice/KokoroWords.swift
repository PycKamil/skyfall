import Foundation

// ---------------------------------------------------------------------------
// KokoroWords — how to say English words that are not in Kokoro's lexicon
//
// The lexicon has "email" and not "emails", "reminder" and not "reminders",
// and few names of apps. sherpa-onnx leaves out a word it does not find, so
// every one needs a pronunciation: from its ending, from the words it is made
// of, letter by letter for an abbreviation, or else by the spelling.
// ---------------------------------------------------------------------------

struct KokoroWords {
    typealias Sounds = [Substring]

    private(set) var known: [String: Sounds]
    /// Lines for the lexicon that sherpa-onnx reads next to the downloaded ones.
    private(set) var added: [String: Sounds] = [:]

    /// Names nobody can tell from the spelling.
    private static let names = """
        skyfall s k ˈ I f ˌ ɔ l
        opened ˈ O p ᵊ n d
        figma f ˈ ɪ ɡ m ə
        spotify s p ˈ ɑ ɾ ə f ˌ I
        xcode ˈ ɛ k s k ˌ O d
        gmail ʤ ˈ i m ˌ A l
        wifi w ˈ I f ˌ I
        uber ˈ u b ə ɹ
        trello t ɹ ˈ ɛ l O
        jira ʤ ˈ ɪ ɹ ə
        reddit ɹ ˈ ɛ d ɪ t
        wikipedia w ˌ ɪ k ə p ˈ i d i ə
        kubernetes k ˌ u b ə ɹ n ˈ ɛ ɾ i z
        tiktok t ˈ ɪ k t ˌ ɑ k
        airbnb ˈ ɛ ɹ b i ˌ ɛ n b ˈ i
        krakow k ɹ ˈ ɑ k ˌ W
        whatsapp w ˈ ʌ t s ˌ æ p
        """

    init(lexicon source: String) {
        known = [:]
        known.reserveCapacity(200_000)
        for line in source.split(whereSeparator: \.isNewline) {
            let parts = line.split(whereSeparator: { $0 == " " || $0 == "\t" })
            guard let word = parts.first?.lowercased(), parts.count > 1, known[word] == nil else { continue }
            known[word] = Array(parts.dropFirst())
        }
        for line in Self.names.split(separator: "\n") {
            let parts = line.split(separator: " ")
            add(String(parts[0]), Array(parts.dropFirst()))
        }
        addEndings()
    }

    var supplement: String {
        added.map { "\($0.key) \($0.value.joined(separator: " "))\n" }.sorted().joined()
    }

    /// Gives every English word of `text` a pronunciation. True when the
    /// supplement grew, so that the model has to read it again.
    mutating func learn(_ text: String) -> Bool {
        let before = added.count
        for word in Self.words(in: text) where known[word.lowercased()] == nil {
            add(word.lowercased(), sounds(of: word))
        }
        return added.count > before
    }

    /// Latin letters without their marks, "Żabka" as "Zabka", which the
    /// lexicon and sherpa-onnx know. Chinese stays as it is.
    static func plain(_ text: String) -> String {
        String(text.replacingOccurrences(of: "’", with: "'").flatMap { character -> String in
            guard let scalar = character.unicodeScalars.first, (0xC0...0x24F).contains(scalar.value)
                || (character.unicodeScalars.count > 1 && scalar.properties.isAlphabetic && scalar.value < 0x80)
            else { return String(character) }
            switch character {
            case "ł": return "l"
            case "Ł": return "L"
            case "ß": return "ss"
            case "æ": return "ae"
            case "ø": return "o"
            case "Ø": return "O"
            case "×", "÷": return " "
            default: return String(character).folding(options: .diacriticInsensitive, locale: nil)
            }
        })
    }

    static func words(in text: String) -> [String] {
        text.matches(of: /[A-Za-z]+(?:'[A-Za-z]+)*/).map { String($0.output) }
    }

    private mutating func add(_ word: String, _ sounds: Sounds) {
        guard known[word] == nil, !sounds.isEmpty else { return }
        known[word] = sounds
        added[word] = sounds
    }

    // MARK: Endings

    private static let voiceless: Set<Substring> = ["p", "t", "k", "f", "θ", "s", "ʃ", "ʧ"]
    private static let hissing: Set<Substring> = ["s", "z", "ʃ", "ʒ", "ʧ", "ʤ"]

    private static func plural(_ sounds: Sounds) -> Sounds {
        guard let last = sounds.last else { return sounds }
        return sounds + (hissing.contains(last) ? ["ᵻ", "z"] : voiceless.contains(last) ? ["s"] : ["z"])
    }

    private static func past(_ sounds: Sounds) -> Sounds {
        guard let last = sounds.last else { return sounds }
        return sounds + (last == "t" || last == "d" ? ["ᵻ", "d"] : voiceless.contains(last) ? ["t"] : ["d"])
    }

    private static let vowels: Set<Character> = ["a", "e", "i", "o", "u"]

    /// The regular forms of the words in the lexicon, before anything is said:
    /// a word learned later costs a new start of the model.
    private mutating func addEndings() {
        for (word, sounds) in known where word.count > 2 && word.count < 16 && word.allSatisfy({ $0.isASCII && $0.isLetter }) {
            let last = word.last!, before = word.dropLast().last!
            let turnsY = last == "y" && !Self.vowels.contains(before)
            let stem = String(word.dropLast())
            if last != "s" || word.hasSuffix("ss") {
                let hisses = ["s", "x", "z", "ch", "sh"].contains { word.hasSuffix($0) }
                add(turnsY ? stem + "ies" : word + (hisses ? "es" : "s"), Self.plural(sounds))
            }
            guard !word.hasSuffix("ed"), !word.hasSuffix("ing"), !word.hasSuffix("s") || word.hasSuffix("ss") else { continue }
            add(turnsY ? stem + "ied" : last == "e" ? word + "d" : word + "ed", Self.past(sounds))
            add(last == "e" && before != "e" ? stem + "ing" : word + "ing", sounds + ["ɪ", "ŋ"])
        }
    }

    // MARK: One word

    /// Never empty for a word with letters.
    func sounds(of word: String) -> Sounds {
        let lowered = word.lowercased()
        if let sounds = known[lowered] { return sounds }
        // "Anna's" sounds like "Annas".
        if let quote = word.firstIndex(of: "'") {
            let base = sounds(of: String(word[..<quote]))
            let rest = word[word.index(after: quote)...].lowercased()
            return rest == "s" ? Self.plural(base) : base + sounds(of: rest)
        }
        if let spelled = spelledOut(word) { return spelled }
        let parts = Self.humps(word)
        if parts.count > 1 { return joined(parts.map { sounds(of: $0) }) }
        if let sounds = withEnding(lowered) ?? compound(lowered) { return sounds }
        return bySpelling(lowered)
    }

    /// "PDF", "PDFs", "npm": by its letters.
    private func spelledOut(_ word: String) -> Sounds? {
        var letters = Substring(word)
        let hasPlural = letters.count > 2 && letters.last == "s" && letters.dropLast().allSatisfy(\.isUppercase)
        if hasPlural { letters = letters.dropLast() }
        let isCapitals = letters.count <= 5 && letters.allSatisfy(\.isUppercase)
        let hasNoVowel = letters.count <= 5 && !letters.lowercased().contains { Self.vowels.contains($0) || $0 == "y" }
        guard letters.count == 1 || isCapitals || hasNoVowel else { return nil }
        let names = letters.lowercased().map { letter in
            letter == "w" ? ["d", "ˈ", "ʌ", "b", "ᵊ", "l", "j", "u"] : letter == "a" ? ["ˈ", "A"] : known[String(letter)] ?? []
        }
        let sounds = joined(names, stressesLast: true)
        return sounds.isEmpty ? nil : hasPlural ? Self.plural(sounds) : sounds
    }

    /// "GitHub" is "Git" and "Hub"; "ChatGPT" is "Chat" and "GPT".
    private static func humps(_ word: String) -> [String] {
        var parts: [String] = []
        let letters = Array(word)
        for (index, letter) in letters.enumerated() {
            let starts = index > 0 && letter.isUppercase
                && (letters[index - 1].isLowercase || (index + 1 < letters.count && letters[index + 1].isLowercase))
            if parts.isEmpty || starts { parts.append("") }
            parts[parts.count - 1].append(letter)
        }
        return parts
    }

    /// The main stress is on one part only.
    private func joined(_ parts: [Sounds], stressesLast: Bool = false) -> Sounds {
        let main = stressesLast ? parts.count - 1 : 0
        return parts.enumerated().flatMap { index, sounds in
            index == main ? sounds : sounds.map { $0 == "ˈ" ? "ˌ" : $0 }
        }
    }

    /// Of a word that is not in the lexicon itself, or with a doubled letter.
    private func withEnding(_ word: String) -> Sounds? {
        func base(_ stem: Substring) -> Sounds? {
            let stem = String(stem)
            guard stem.count > 2 else { return nil }
            if let sounds = known[stem] ?? known[stem + "e"] ?? compound(stem) { return sounds }
            guard stem.last == stem.dropLast().last else { return nil }
            return known[String(stem.dropLast())]
        }
        if word.hasSuffix("s"), !word.hasSuffix("ss"), let sounds = base(word.dropLast()) { return Self.plural(sounds) }
        if word.hasSuffix("ed"), let sounds = base(word.dropLast(2)) { return Self.past(sounds) }
        if word.hasSuffix("ing"), let sounds = base(word.dropLast(3)) { return sounds + ["ɪ", "ŋ"] }
        if word.hasSuffix("ly"), let sounds = base(word.dropLast(2)) { return sounds + ["l", "i"] }
        if word.hasPrefix("un"), let sounds = known[String(word.dropFirst(2))], word.count > 5 { return ["ˌ", "ʌ", "n"] + sounds }
        if word.hasPrefix("re"), let sounds = known[String(word.dropFirst(2))], word.count > 5 { return ["ɹ", "ˌ", "i"] + sounds }
        return nil
    }

    /// Two words written as one, "dropbox", split where both are longest.
    private func compound(_ word: String) -> Sounds? {
        guard word.count >= 6 else { return nil }
        let splits = (3...(word.count - 3)).sorted { min($0, word.count - $0) > min($1, word.count - $1) }
        for split in splits {
            if let first = known[String(word.prefix(split))], let second = known[String(word.dropFirst(split))] {
                return joined([first, second])
            }
        }
        return nil
    }

    // MARK: By the spelling

    private static let spellings: [(String, Sounds)] = [
        ("tion", ["ʃ", "ə", "n"]), ("sch", ["ʃ"]), ("igh", ["I"]), ("tch", ["ʧ"]),
        ("ch", ["ʧ"]), ("sh", ["ʃ"]), ("th", ["θ"]), ("ph", ["f"]), ("ck", ["k"]), ("ng", ["ŋ"]), ("qu", ["k", "w"]),
        ("wh", ["w"]), ("sz", ["ʃ"]), ("cz", ["ʧ"]), ("rz", ["ʒ"]), ("kn", ["n"]), ("wr", ["ɹ"]),
        ("ee", ["i"]), ("ea", ["i"]), ("oo", ["u"]), ("ou", ["W"]), ("ow", ["O"]), ("ai", ["A"]), ("ay", ["A"]),
        ("oi", ["Y"]), ("oy", ["Y"]), ("au", ["ɔ"]), ("aw", ["ɔ"]), ("ie", ["i"]), ("ei", ["A"]), ("ew", ["u"]),
        ("er", ["ə", "ɹ"]), ("ar", ["ɑ", "ɹ"]), ("or", ["ɔ", "ɹ"]), ("ir", ["ɜ", "ɹ"]), ("ur", ["ɜ", "ɹ"]),
        ("ce", ["s", "ɛ"]), ("ci", ["s", "ɪ"]), ("cy", ["s", "i"]),
        ("a", ["æ"]), ("b", ["b"]), ("c", ["k"]), ("d", ["d"]), ("e", ["ɛ"]), ("f", ["f"]), ("g", ["ɡ"]), ("h", ["h"]),
        ("i", ["ɪ"]), ("j", ["ʤ"]), ("k", ["k"]), ("l", ["l"]), ("m", ["m"]), ("n", ["n"]), ("o", ["ɑ"]), ("p", ["p"]),
        ("q", ["k"]), ("r", ["ɹ"]), ("s", ["s"]), ("t", ["t"]), ("u", ["ʌ"]), ("v", ["v"]), ("w", ["w"]), ("x", ["k", "s"]),
        ("y", ["i"]), ("z", ["z"]),
    ]
    private static let vowelSounds: Set<Substring> = ["i", "u", "W", "O", "A", "Y", "ɔ", "ə", "ɑ", "ɜ", "ɛ", "ɪ", "æ", "ʌ", "I"]

    /// A guess, with the stress on the last vowel but one.
    private func bySpelling(_ word: String) -> Sounds {
        var rest = Substring(word)
        var sounds: Sounds = []
        while let first = rest.first {
            // A doubled consonant is said once, and an E at the end is not.
            if rest.count > 1, rest.dropFirst().first == first, !Self.vowels.contains(first) { rest = rest.dropFirst(); continue }
            if rest == "e", sounds.contains(where: Self.vowelSounds.contains) { break }
            if rest.count == 1, let open = ["a": "ə", "i": "i", "o": "O", "u": "u"][String(rest)] {
                sounds.append(Substring(open))
                break
            }
            guard let (spelling, said) = Self.spellings.first(where: { rest.hasPrefix($0.0) }) else {
                rest = rest.dropFirst()
                continue
            }
            sounds += said
            rest = rest.dropFirst(spelling.count)
        }
        let beats = sounds.indices.filter { Self.vowelSounds.contains(sounds[$0]) }
        if let stress = beats.dropLast().last ?? beats.last { sounds.insert("ˈ", at: stress) }
        return sounds
    }
}
