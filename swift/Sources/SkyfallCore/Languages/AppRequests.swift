import Foundation

// ---------------------------------------------------------------------------
// Requests about an app, in a language whose verb comes last
//
// "슬랙 앱을 열어줘" is a name and, after it, a particle, a verb and a polite
// ending. Languages with the verb first say it the way English does, which
// Grammar.swift reads.
// ---------------------------------------------------------------------------

struct AppRequestWords: Sendable {
    /// The verb as it stands last, before a polite ending. A longer one that
    /// ends the same goes first.
    var open: [String] = []
    var quit: [String] = []
    /// These also switch settings on and off, so they need the whole name of
    /// an app: "블루투스 켜줘" is not about Bluetooth File Exchange.
    var turnOn: [String] = []
    var turnOff: [String] = []
    /// A verb can stand apart even where the case ending attaches to the name.
    var spacedVerbs = false
    /// Longer phrases to leave to the planner ("restart" is not "start").
    var except: [String] = []
    /// Verb-first open/quit/turnOn words (e.g. "打开", "退出" in Chinese; "włącz" in Polish).
    var openFirst: [String] = []
    var quitFirst: [String] = []
    var turnOnFirst: [String] = []
    /// Polite openings stripped before an app request.
    var openings: [String] = []
    /// After the verb: "please", "could you".
    var endings: [String] = []
    /// Words between the name and the verb that say nothing about it.
    var fillers: [String] = []
    /// Attached to the name.
    var particles: [String] = []
    /// Ambiguous endings like the i in "Takvimi". Only try them with this
    /// language's verbs, never in an unrelated request like "quit Mini".
    var bareEndings: [String] = []
    /// What an app is, said after its name: "Slack app", "Aside browser".
    var kinds: [String]
    /// What people call an app, to its name. macOS knows the names of the apps
    /// that are translated; these are the others.
    var nicknames: [String: String] = [:]
}

struct AppRequest: Equatable {
    enum Verb { case open, quit, turnOn, turnOff }
    var verb: Verb
    var name: String
    /// A second reading only when the name could itself end this way.
    var stem: String?

    var names: [String] {
        if let stem { return [name, stem] }
        return [name]
    }
}

extension Language {
    /// "슬랙 열어줘": open 슬랙. Whether there is such an app is not known here.
    static func appRequest(in task: String) -> AppRequest? {
        all.lazy.compactMap { $0.appRequest(in: task) }.first
    }

    private func appRequest(in task: String) -> AppRequest? {
        let edges = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ".,!?~。！？"))
        var head = task.precomposedStringWithCanonicalMapping.trimmingCharacters(in: edges)
        while let opening = apps.openings.filter({
            if apps.spacedVerbs { return head.lowercased().hasPrefix($0 + " ") || head.lowercased().hasPrefix($0 + ",") }
            return attachesEndings ? head.lowercased().hasPrefix($0) : head.lowercased().hasPrefix($0 + " ")
        }).max(by: { $0.count < $1.count }) {
            head = String(head.dropFirst(opening.count)).trimmingCharacters(in: edges)
        }
        func matchFirst(_ verb: String, in text: String) -> Bool {
            let lowered = text.lowercased()
            return attachesEndings ? lowered.hasPrefix(verb) : lowered.hasPrefix(verb + " ")
        }
        if let verb = apps.turnOnFirst.first(where: { matchFirst($0, in: head) }) {
            let name = withoutPoliteEnding(String(head.dropFirst(verb.count))).trimmingCharacters(in: edges)
            return name.isEmpty ? nil : AppRequest(verb: .turnOn, name: name.lowercased())
        }
        let firstVerbs: [(AppRequest.Verb, [String])] = [(.open, apps.openFirst), (.quit, apps.quitFirst)]
        for (verb, prefixes) in firstVerbs {
            if let prefix = prefixes.filter({ matchFirst($0, in: head) }).max(by: { $0.count < $1.count }) {
                let name = withoutPoliteEnding(String(head.dropFirst(prefix.count))).trimmingCharacters(in: edges)
                return name.isEmpty ? nil : AppRequest(verb: verb, name: name.lowercased())
            }
        }
        guard !apps.open.isEmpty || !apps.quit.isEmpty || !apps.turnOn.isEmpty || !apps.turnOff.isEmpty else { return nil }
        var rest = head.lowercased(with: Locale(identifier: code))
        let gap = apps.spacedVerbs ? " " : ""
        /// Take one of the words off the end.
        func cut(_ words: [String], separator: String) -> Bool {
            guard let word = words.filter({ rest.hasSuffix(separator + $0) }).max(by: { $0.count < $1.count }) else { return false }
            rest = String(rest.dropLast(word.count)).trimmingCharacters(in: edges)
            return true
        }
        while cut(apps.endings, separator: gap) {}
        guard !apps.except.contains(where: { rest == $0 || rest.hasSuffix(gap + $0) }) else { return nil }
        let verbs: [(AppRequest.Verb, [String])] = [
            (.open, apps.open), (.quit, apps.quit), (.turnOn, apps.turnOn), (.turnOff, apps.turnOff),
        ]
        guard let verb = verbs.first(where: { cut($0.1, separator: gap) })?.0 else { return nil }
        while cut(apps.fillers, separator: " ") {}
        guard !rest.isEmpty else { return nil }
        // In languages with both forms, "Safari'yi" marks the ending
        // explicitly, whereas the i in "Safari" may belong to the name.
        guard !apps.bareEndings.isEmpty else { return AppRequest(verb: verb, name: rest) }
        if cut(apps.particles, separator: "") {
            return rest.isEmpty ? nil : AppRequest(verb: verb, name: rest)
        }
        let name = rest
        let hasEnding = cut(apps.bareEndings, separator: "")
        return AppRequest(verb: verb, name: name, stem: hasEnding && !rest.isEmpty ? rest : nil)
    }

    /// "슬랙을" is 슬랙. A name may end like that itself ("플로"), so the whole
    /// is tried first.
    static func withoutParticle(_ name: String) -> String? {
        cutting(name) { $0.apps.particles }
    }

    /// "aside browser" is aside.
    static func withoutKind(_ name: String) -> String? {
        cutting(name) { $0.apps.kinds }
    }

    private static func cutting(_ name: String, _ words: (Language) -> [String]) -> String? {
        for language in all {
            let ending = words(language).filter { word in
                name.hasSuffix((language.attachesEndings ? "" : " ") + word) && name.count > word.count
            }.max { $0.count < $1.count }
            guard let ending else { continue }
            let rest = String(name.dropLast(ending.count)).trimmingCharacters(in: .whitespaces)
            if !rest.isEmpty { return rest }
        }
        return nil
    }

    /// The nicknames of all languages, both sides as `AppIndex.joined`.
    static let nicknames: [String: String] = all.reduce(into: [:]) { names, language in
        for (nickname, name) in language.apps.nicknames { names[AppIndex.joined(nickname)] = AppIndex.joined(name) }
    }
}
