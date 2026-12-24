import Foundation

// ---------------------------------------------------------------------------
// Whole requests in another language
//
// Commands.swift reads one command. A request may be several, with something
// to write in it: "responde al correo de la factura y di pagaré el viernes".
// The planner takes requests apart by their English words, so a language that
// puts the verb first brings two things:
//
// - `english`, the request with its frame in English: "reply to the email de
//   la factura and say pagaré el viernes". What is to be written, and every
//   name on the screen, stays as it was said.
// - `terms`, the words the rules know on a button or in a request ("Nueva
//   nota" is "new note"), so that both are compared in one language.
// ---------------------------------------------------------------------------

struct RequestWords: Sendable {
    /// The request in the English the rules read; nil when it is not one of
    /// this language, or a question, which is answered as it was asked.
    var english: @Sendable (_ request: String) -> String? = { _ in nil }
    /// No English word is here: these apply to every text.
    var terms: [String: String] = [:]
    /// Two words for one: "cambiar nombre" is "rename".
    var pairs: [String: [String: String]] = [:]
    /// Short words English may have too ("la", "con"). They count only in a
    /// text that is clearly in this language.
    var fillers: [String: String] = [:]
    /// Of the fillers, those that count in any text: no one says them in English.
    var ownFillers: Set<String> = []
    /// Put after its noun, where English has it before: "mensaje nuevo".
    var followsNoun: Set<String> = []
    /// First words of a question or of a request to be told something.
    var questions: Set<String> = []
    /// Hesitations, corrections and pointing (Spoken.swift).
    var spoken = SpokenWords()
}

/// The request with its frame in English. One in English, or in a language
/// without `RequestWords`, comes back as it is.
public func requestInEnglish(_ request: String) -> String {
    Language.all.lazy.compactMap { $0.requests.english(request) }.first ?? request
}

// The model is tuned on English screens: it takes "Forward" for "forward the
// factura to Ana", and not "Reenviar". A control whose name is all known words
// is offered under its English one; a title keeps its own.

extension Element {
    /// The element as the model reads it.
    public var forModel: ModelElement { ModelElement(role: role, label: nameInEnglish(label) ?? label) }
}

private func nameInEnglish(_ label: String) -> String? {
    guard label.utf16.count <= 40 else { return nil }
    let tokens = spokenAsIs(label)
    guard Language.knowsAll(tokens) else { return nil }
    let name = Language.inRuleWords(tokens).joined(separator: " ")
    return name.prefix(1).uppercased() + name.dropFirst()
}

/// "click Guardar" -> "click Save", as the button is offered.
func requestForModel(_ request: String) -> String {
    for verb in ["click ", "double-click ", "press ", "select ", "choose ", "open ", "go to "] where request.hasPrefix(verb) {
        if let name = nameInEnglish(String(request.dropFirst(verb.count))) { return verb + name }
    }
    return request
}

extension Language {
    private static let withTerms = all.filter { !$0.requests.terms.isEmpty }

    /// The words of a text with those the rules know in English.
    static func inRuleWords(_ tokens: [String]) -> [String] {
        for language in withTerms {
            if let found = language.requests.ruleWords(tokens) { return found }
        }
        return tokens
    }

    /// True when each of these words has an English one, at least one of them
    /// more than an article.
    fileprivate static func knowsAll(_ tokens: [String]) -> Bool {
        withTerms.contains { language in
            let words = language.requests
            var rest = tokens[...], named = false
            while let token = rest.popFirst() {
                if let next = rest.first, words.pairs[token]?[next] != nil {
                    rest.removeFirst()
                    named = true
                } else if words.terms[token] != nil {
                    named = true
                } else if words.fillers[token] == nil {
                    return false
                }
            }
            return named
        }
    }

    static func asksInWords(_ first: String) -> Bool {
        all.contains { $0.requests.questions.contains(first) }
    }
}

extension RequestWords {
    fileprivate func ruleWords(_ tokens: [String]) -> [String]? {
        let known = tokens.contains { terms[$0] != nil || pairs[$0] != nil }
        guard known || tokens.contains(where: ownFillers.contains) || tokens.count(where: { fillers[$0] != nil }) >= 2
        else { return nil }
        var result: [String] = []
        var index = 0
        while index < tokens.count {
            let token = tokens[index]
            if index + 1 < tokens.count, let both = pairs[token]?[tokens[index + 1]] {
                result.append(both)
                index += 2
                continue
            }
            let word = terms[token] ?? fillers[token] ?? token
            if followsNoun.contains(token), let noun = result.last, index > 0,
                fillers[tokens[index - 1]] == nil, !rankingStopWords.contains(noun) {
                result.insert(word, at: result.count - 1)
            } else {
                result.append(word)
            }
            index += 1
        }
        return result
    }
}
