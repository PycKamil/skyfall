import Foundation

// ---------------------------------------------------------------------------
// How requests are spoken
//
// Hesitations, sentences that stop halfway and corrections come before any
// rule reads the request. RequestGate.swift, Corrections.swift and
// Pointing.swift decide what follows from them; a language brings its words.
// ---------------------------------------------------------------------------

struct SpokenWords: Sendable {
    /// Said before a request, or alone: "a ver", "bueno".
    var hesitations: [[String]] = []
    /// A request in this language that ends on one of these goes on.
    var hanging: Set<String> = []
    /// A yes of more than one word.
    var goAheads: Set<String> = []
    /// "No, espera". `clear`: no one says it in a command for another reason.
    var takesBack: [(words: [String], clear: Bool)] = []
    /// A command's first word: "abre", "ábrelo".
    var isOrder: @Sendable (_ word: String) -> Bool = { _ in false }
    /// Orders whose object is a control: "pulsa Siguiente, no, Atrás".
    var points: Set<String> = []
    /// What belongs to an order and is kept with it: "ve a", "haz clic en".
    var particles: [String: Set<String>] = [:]
    /// Someone's own text follows.
    var quotes: Set<String> = []
    var opensText: Set<String> = []
    /// "Ventanas con no", "di no".
    var beforePlainNo: Set<String> = []
    var calledOff: Set<String> = []
    /// Asks what the control under the mouse is.
    var asksAboutPointed: @Sendable (_ text: String) -> Bool = { _ in false }
    /// What is said about it, in the language it was asked in.
    var describes: @Sendable (PointedControl) -> String = { $0.spokenDescription }
}

extension Language {
    private static let spoken = all.map(\.requests.spoken)

    public static let hesitations = spoken.flatMap(\.hesitations)
    public static let goAheads = spoken.reduce(into: Set<String>()) { $0.formUnion($1.goAheads) }
    static let takesBack = spoken.flatMap(\.takesBack)
    static let pointingOrders = spoken.reduce(into: Set<String>()) { $0.formUnion($1.points) }
    static let orderParticles = spoken.reduce(into: [String: Set<String>]()) { $0.merge($1.particles) { $0.union($1) } }
    static let quotingOrders = spoken.reduce(into: Set<String>()) { $0.formUnion($1.quotes) }
    static let textOpeners = spoken.reduce(into: Set<String>()) { $0.formUnion($1.opensText) }
    static let beforePlainNo = spoken.reduce(into: Set<String>()) { $0.formUnion($1.beforePlainNo) }
    static let calledOff = spoken.reduce(into: Set<String>()) { $0.formUnion($1.calledOff) }

    static func isOrder(_ word: String) -> Bool { spoken.contains { $0.isOrder(word) } }
    static func asksAboutPointed(_ text: String) -> Bool { spoken.contains { $0.asksAboutPointed(text) } }
    static func description(of control: PointedControl, asked: String) -> String {
        spoken.first { $0.asksAboutPointed(asked) }?.describes(control) ?? control.spokenDescription
    }

    /// "Abre la", "responde al correo de": more is coming.
    public static func isUnfinished(_ text: String) -> Bool {
        guard let last = spokenAsIs(text).last else { return false }
        return all.contains { $0.requests.spoken.hanging.contains(last) && $0.requests.english(text) != nil }
    }
}
