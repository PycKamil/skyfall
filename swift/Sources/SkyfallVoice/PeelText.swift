import Foundation

// ---------------------------------------------------------------------------
// PeelText — what Peel Listen 1 writes, as people write it
//
// The model gives lowercase words with marks ("hey <cap> peel <cap> <,>") and
// numbers as words. Swift version of `_tidy` and `to_digits` from
// peel_listen.py (Banana Peel Labs, Apache-2.0), without its list of phrases
// to leave alone.
// ---------------------------------------------------------------------------

enum PeelText {
    static func written(_ raw: String) -> String { digits(tidy(raw)) }

    /// "hey <cap> peel <cap> <,>" becomes "Hey Peel,".
    static func tidy(_ raw: String) -> String {
        var out: [String] = []
        let spaced = raw.replacingOccurrences(of: "(<[^<> ]+>)", with: " $1 ", options: .regularExpression)
        for word in spaced.split(whereSeparator: \.isWhitespace).map(String.init) {
            switch word {
            case "<cap>":
                guard let last = out.last, let at = last.firstIndex(where: { ("a"..."z").contains($0) }) else { continue }
                out[out.count - 1] = last.replacingCharacters(in: at...at, with: last[at].uppercased())
            case "<upp>":
                guard let last = out.last else { continue }
                out[out.count - 1] = last.uppercased()
            case "<.>", "<,>", "<?>":
                guard !out.isEmpty else { continue }
                out[out.count - 1].append(word[word.index(after: word.startIndex)])
            case "<unk>":
                continue
            default:
                out.append(word)
            }
        }
        return out.joined(separator: " ")
    }

    /// "fifty three" becomes 53 and "seven thirty pm" becomes 7:30 pm. Numbers
    /// under ten stay words unless a unit, a time or another number beside
    /// them calls for digits.
    static func digits(_ text: String) -> String {
        var numbers = SpokenNumbers(text)
        return numbers.written()
    }
}

private let ones = [
    "zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve",
    "thirteen", "fourteen", "fifteen", "sixteen", "seventeen", "eighteen", "nineteen",
]
private let tens = ["twenty", "thirty", "forty", "fifty", "sixty", "seventy", "eighty", "ninety"]
private let tenValues = Dictionary(uniqueKeysWithValues: tens.enumerated().map { ($1, 20 + 10 * $0) })
private let values = tenValues.merging(ones.enumerated().map { ($1, $0) }) { $1 }
private let singleDigits = Set(ones.prefix(10))
private let scales = ["thousand": 1_000, "million": 1_000_000, "billion": 1_000_000_000]
private let places: [String: Int] = {
    let first = [
        "first", "second", "third", "fourth", "fifth", "sixth", "seventh", "eighth", "ninth", "tenth", "eleventh",
        "twelfth", "thirteenth", "fourteenth", "fifteenth", "sixteenth", "seventeenth", "eighteenth", "nineteenth",
    ]
    return Dictionary(uniqueKeysWithValues: first.enumerated().map { ($1, $0 + 1) })
        .merging(tenValues.map { (String($0.dropLast()) + "ieth", $1) }) { $1 }
}()
private let decades = Dictionary(uniqueKeysWithValues: tenValues.map { (String($0.dropLast()) + "ies", $1) })
private let months: Set = [
    "january", "february", "march", "april", "may", "june", "july", "august", "september", "october", "november",
    "december",
]
private let units: Set = [
    "seconds", "minutes", "hours", "degrees", "miles", "kilometers", "meters", "feet", "inches", "pounds", "ounces",
    "grams", "kilograms", "cups", "tablespoons", "teaspoons", "liters", "litres", "gallons", "quarts", "pints",
    "megabytes", "gigabytes", "minute", "hour", "second", "cents", "degree", "percent", "dollars",
]
private let clockWords: Set = ["am", "pm", "o'clock"]
private let beforeTime: Set = ["at", "for", "to", "by", "until", "till", "from", "around", "about", "before", "after", "it's", "is"]
private let labels: Set = [
    "number", "chapter", "episode", "season", "page", "room", "channel", "level", "step", "volume", "route", "highway",
]
private let mathWords: Set = ["plus", "minus", "times", "divided", "multiplied"]
private let links: Set = ["and", "or", "to", "by", "plus", "minus", "times", "over", "than", "divided by", "multiplied by"]
/// Twenty One Pilots, Forty Niners, twenty something.
private let names: Set = ["pilots", "niners", "something", "somethings"]

private struct SpokenNumbers {
    /// A number and the word after it.
    private typealias Number = (value: Int, next: Int)

    private enum Kind {
        /// No number, or one that is written in only one way.
        case settled
        case digits
        /// Stays in words unless its neighbours are digits.
        case unsure
    }

    private struct Piece {
        var text: String
        var start: Int
        var next: Int
        var kind: Kind
    }

    private let parts: [(word: String, marks: String)]
    private var words: [String]

    init(_ text: String) {
        parts = text.split(whereSeparator: \.isWhitespace).map { word in
            let marks = word.reversed().prefix { ".,?!".contains($0) }.count
            return (String(word.dropLast(marks)), String(word.suffix(marks)))
        }
        words = parts.map { $0.word.lowercased() }
    }

    private func word(_ i: Int) -> String { words.indices.contains(i) ? words[i] : "" }
    /// A number never runs on past a comma or a full stop.
    private func ends(_ i: Int) -> Bool { parts.indices.contains(i) ? !parts[i].marks.isEmpty : true }
    private func follows(_ i: Int) -> String { ends(i - 1) ? "" : word(i) }
    private func isDigit(_ word: String) -> Bool { (1...9).contains(values[word] ?? 0) }
    private func original(_ range: Range<Int>) -> String { parts[range].map(\.word).joined(separator: " ") }

    mutating func written() -> String {
        var pieces: [Piece] = []
        var i = 0
        while i < parts.count {
            let piece = find(i) ?? Piece(text: parts[i].word, start: i, next: i + 1, kind: .settled)
            pieces.append(piece)
            i = piece.next
        }
        // "five or fifteen" should not become "five or 15".
        let numbers = pieces.indices.filter { pieces[$0].kind != .settled }
        for order in [numbers, numbers.reversed()] {
            for (a, b) in zip(order, order.dropFirst()) where pieces[a].kind == .digits && pieces[b].kind == .unsure {
                let from = pieces[min(a, b)].next, to = pieces[max(a, b)].start
                let between = words[from..<to]
                let linked = links.contains(between.joined(separator: " "))
                    || between.first.map(units.contains) == true && (between.count == 1 || between.dropFirst() == ["and"])
                if linked, !(from - 1..<to).contains(where: ends) { pieces[b].kind = .digits }
            }
        }
        return pieces.map { piece in
            (piece.kind == .unsure ? original(piece.start..<piece.next) : piece.text) + parts[piece.next - 1].marks
        }.joined(separator: " ")
    }

    /// 0 to 99.
    private func small(_ i: Int) -> Number? {
        guard let value = values[word(i)] else { return nil }
        if value >= 20, isDigit(follows(i + 1)) { return (value + values[word(i + 1)]!, i + 2) }
        return (value, i + 1)
    }

    /// The small number that goes on with one ending before `j`, with or without "and".
    private func after(_ j: Int) -> Number? {
        guard !ends(j - 1), let more = small(word(j) == "and" && !ends(j) ? j + 1 : j),
              more.value != 0, follows(more.next) != "hundred"
        else { return nil }
        return more
    }

    private func number(_ i: Int) -> Number? {
        var total = 0, j = i, limit = 1_000_000_000_000
        while true {
            var part = j == i || !ends(j - 1) ? small(j) : nil
            if j > i, part == nil, follows(j) == "and", !ends(j) {
                part = small(j + 1)
                if let found = part, follows(found.next) == "hundred" { part = nil }
            }
            guard var (value, next) = part else { return j > i ? (total, j) : nil }
            if value != 0, follows(next) == "hundred" {
                (value, next) = (value * 100, next + 1)
                if let more = after(next) { (value, next) = (value + more.value, more.next) }
            }
            if value != 0, let scale = scales[follows(next)], scale < limit {
                (total, j, limit) = (total + value * scale, next + 1, scale)
                continue
            }
            return value < limit && (value != 0 || total == 0) ? (total + value, next) : (total, j)
        }
    }

    private static func write(_ value: Int) -> String {
        for name in ["billion", "million"] {
            let scale = scales[name]!
            if value >= scale, value % scale == 0 { return "\(value / scale) \(name)" }
        }
        guard value >= 10_000 else { return String(value) }
        var out = ""
        for (index, digit) in String(value).reversed().enumerated() {
            if index > 0, index % 3 == 0 { out.append(",") }
            out.append(digit)
        }
        return String(out.reversed())
    }

    private static func place(_ value: Int) -> String {
        if (11...13).contains(value % 100) { return "\(value)th" }
        return "\(value)" + ([1: "st", 2: "nd", 3: "rd"][value % 10] ?? "th")
    }

    private static func padded(_ value: Int) -> String { value < 10 ? "0\(value)" : "\(value)" }

    /// Whatever number starts at word `i`.
    private mutating func find(_ i: Int) -> Piece? {
        func piece(_ text: String, _ next: Int, _ kind: Kind = .digits) -> Piece {
            Piece(text: text, start: i, next: next, kind: kind)
        }
        let before = i == 0 || ends(i - 1) ? "" : word(i - 1)
        let dated = months.contains(before)
            || before == "the" && places[word(i)] != nil && follows(i + 1) == "of" && months.contains(word(i + 2))
        if let place = places[word(i)], dated || place >= 10 { return piece(Self.place(place), i + 1) }
        if let ten = tenValues[word(i)], let place = places[follows(i + 1)], place < 10,
           word(i + 1) != "second" || months.contains(before)
               || before == "the" && (ends(i + 1) || word(i + 2) == "of")
        {
            return piece(Self.place(ten + place), i + 2)
        }

        var run = i
        while singleDigits.contains(word(run)) || run > i && word(run) == "oh" {
            run += 1
            if ends(run - 1) { break }
        }
        let said = (i..<run).map { values[word($0)] ?? 0 }
        // "divided by four thirty" is not a time.
        let sums = mathWords.contains(before) || before == "by" && i > 1 && mathWords.contains(word(i - 2))
        if said.count > 2,
           said == [9, 1, 1] || units.contains(follows(run))
               || said.count > 3 && said != Array(said[0]..<said[0] + said.count)
        {
            return piece(said.map(String.init).joined(), run)
        }

        let few = word(i) == "a" && (follows(i + 1) == "hundred" || scales[follows(i + 1)] != nil)
        if few { words[i] = "one" }
        let got = number(i)
        if few { words[i] = "a" }
        guard var (value, j) = got else { return nil }
        var next = follows(j)
        var two = ends(j - 1) ? nil : small(j)
        if word(j) == "oh", !ends(j - 1), !ends(j), isDigit(word(j + 1)) { two = (values[word(j + 1)]!, j + 2) }

        if (17...20).contains(value), j == i + 1, let decade = decades[next] { return piece("\(value)\(decade)s", j + 1) }
        if (11...20).contains(value), next == "hundreds" { return piece("\(value)00s", j + 1) }
        if let second = two, j == i + 1, second.value >= 10 || word(j) == "oh", values[follows(second.next)] == nil {
            let afterwards = follows(second.next)
            let measured = units.contains(afterwards)
            if (1...12).contains(value), second.value < 60,
               clockWords.contains(afterwards) || beforeTime.contains(before) && !(measured || sums)
            {
                return piece("\(value):\(Self.padded(second.value))", second.next)
            }
            if (1...9).contains(value), measured || sums || mathWords.contains(afterwards) {
                // "one seventy eight meters" is 178.
                (value, j, two) = (value * 100 + second.value, second.next, nil)
                next = follows(j)
            } else if (17...20).contains(value), !measured {
                return piece("\(value)\(Self.padded(second.value))", second.next)
            }
        }
        if two != nil || names.contains(next) {
            // "three fifty" could mean many things, so leave the words.
            while let more = two {
                j = more.next
                two = ends(j - 1) ? nil : small(j)
            }
            return piece(original(i..<j), j, .settled)
        }

        var out = Self.write(value)
        var sure = value >= 10 || labels.contains(before) || clockWords.contains(next) || units.contains(next) && value != 1
        if next == "point" || next == "dot", !ends(j) {
            var k = j + 1, tail = ""
            while singleDigits.contains(word(k)) || word(k) == "oh" {
                tail += String(values[word(k)] ?? 0)
                k += 1
                if ends(k - 1) { break }
            }
            if tail.isEmpty, let more = small(k) { (tail, k) = (String(more.value), more.next) }
            if !tail.isEmpty {
                (out, j, sure) = ("\(out).\(tail)", k, true)
                if scales[follows(j)] != nil { (out, j) = ("\(out) \(word(j))", j + 1) }
            }
        }
        if follows(j) == "percent" { return piece(out + "%", j + 1) }
        if ["dollars", "dollar"].contains(follows(j)) {
            j += 1
            if let cents = after(j), ["cents", "cent"].contains(follows(cents.next)),
               out.allSatisfy({ $0.isNumber || $0 == "," })
            {
                return piece("$\(out).\(Self.padded(cents.value))", cents.next + 1)
            }
            return piece("$" + out, j)
        }
        if few, j == i + 2 { return piece(original(i..<j), j, .settled) }
        return piece(out, j, sure ? .digits : .unsure)
    }
}
