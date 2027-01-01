import Foundation

func words(_ text: String) -> [String] {
    var result: [String] = []
    var current = ""
    for ch in text.lowercased() {
        if ch.isLetter || ch.isNumber || ch == "'" {
            current.append(ch)
        } else if !current.isEmpty {
            result.append(current)
            current = ""
        }
    }
    if !current.isEmpty { result.append(current) }
    return result
}

func wordErrors(_ reference: [String], _ hypothesis: [String]) -> Int {
    if reference.isEmpty { return hypothesis.count }
    if hypothesis.isEmpty { return reference.count }
    var previous = Array(0...hypothesis.count)
    var current = [Int](repeating: 0, count: hypothesis.count + 1)
    for i in 1...reference.count {
        current[0] = i
        let r = reference[i - 1]
        for j in 1...hypothesis.count {
            let cost = r == hypothesis[j - 1] ? 0 : 1
            current[j] = min(previous[j] + 1, current[j - 1] + 1, previous[j - 1] + cost)
        }
        swap(&previous, &current)
    }
    return previous[hypothesis.count]
}

func wordErrors(_ reference: String, _ hypothesis: String) -> Int {
    wordErrors(words(reference), words(hypothesis))
}

struct Score: Sendable, Equatable {
    var words: Int
    var errors: Int
    var exact: Int
    var sentences: Int

    init(words: Int, errors: Int, exact: Int, sentences: Int) {
        self.words = words
        self.errors = errors
        self.exact = exact
        self.sentences = sentences
    }

    var right: Double {
        guard words > 0 else { return 0 }
        return 100.0 * Double(words - errors) / Double(words)
    }
}

func score(_ pairs: [(String, String)]) -> Score {
    var totalWords = 0
    var totalErrors = 0
    var exact = 0
    for (reference, hypothesis) in pairs {
        let r = words(reference)
        let h = words(hypothesis)
        let errors = wordErrors(r, h)
        totalWords += r.count
        totalErrors += errors
        if errors == 0 { exact += 1 }
    }
    return Score(words: totalWords, errors: totalErrors, exact: exact, sentences: pairs.count)
}
