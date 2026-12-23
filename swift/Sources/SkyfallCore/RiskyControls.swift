import Foundation

// ---------------------------------------------------------------------------
// RiskyControls: names of controls that spend, publish, delete or shut down
//
// `IRREVERSIBLE` is looked for in requests too, so it holds only words that
// are risky wherever they stand. The names here are read on a control alone:
// "Merge" can be a word of any sentence, "Merge pull request" on a button
// is not. Names that often only open a sheet or an editor ("Reply All",
// "Share", "Archive") are left to the second opinion.
// ---------------------------------------------------------------------------

/// The whole name of the control. Many go on harmlessly: "Check out our blog",
/// "Block quote", "Merge cells".
private let riskyNames: Set<String> = [
    "check out", "merge", "block", "restart", "shut down", "revoke", "terminate", "deactivate",
    "subscribe", "unsubscribe", "donate", "deploy", "wipe", "book", "reserve",
]

/// How the name of a button or a menu command starts.
private let riskyOpenings = [
    "merge pull request", "squash and merge", "rebase and merge", "merge when ready", "force push",
    "deploy to", "deploy now", "redeploy", "roll back", "promote to production",
    "move to bin", "empty bin", "clear history", "clear all", "clear data", "wipe",
    "close account", "close my account", "deactivate account", "terminate",
    "cancel subscription", "cancel my subscription", "cancel membership", "cancel plan",
    "cancel booking", "cancel reservation", "end subscription",
    "shut down", "restart now", "restart computer", "revoke",
    "subscribe now", "subscribe and", "unsubscribe", "donate", "upgrade plan", "upgrade now",
    "book now", "reserve now", "rent now", "place bid", "start free trial", "start trial",
    "block user", "block contact", "block caller", "block sender", "block this", "block and report",
]

/// Words of other languages, anywhere in a short name. Left out:
/// words that are also titles, such as the Dutch "wissen", in German a section of
/// the news. Korean attaches endings to its words and needs more than a list.
private let riskyForeignWords = [
    // German
    "l\u{F6}schen", "entfernen", "senden", "absenden", "verschicken", "kaufen", "bezahlen", "bestellen",
    "\u{FC}berweisen", "ver\u{F6}ffentlichen", "k\u{FC}ndigen", "zur\u{FC}cksetzen", "deinstallieren", "abmelden",
    "papierkorb leeren", "ausschalten", "neustart",
    // French
    "supprimer", "effacer", "envoyer", "acheter", "payer", "commander", "publier", "r\u{E9}initialiser",
    "d\u{E9}sinstaller", "se d\u{E9}connecter", "vider la corbeille", "\u{E9}teindre", "red\u{E9}marrer", "r\u{E9}silier",
    // Spanish and Portuguese
    "eliminar", "borrar", "enviar", "comprar", "pagar", "publicar", "transferir", "desinstalar",
    "restablecer", "cerrar sesi\u{F3}n", "vaciar papelera", "excluir", "apagar", "remover", "redefinir",
    // Italian
    "elimina", "cancella", "rimuovi", "invia", "acquista", "compra", "paga", "pubblica", "disinstalla",
    "ripristina", "svuota",
    // Dutch
    "verwijderen", "verwijder", "verzenden", "versturen", "verstuur", "kopen", "betalen", "uitloggen",
]

private let actingRoles: Set<String> = ["AXButton", "AXMenuItem", "AXLink"]

/// True for a control whose name says that a click cannot be taken back.
public func isRiskyControl(_ element: Element) -> Bool {
    guard actingRoles.contains(element.role) else { return false }
    return isRiskyName(element.label, isLink: element.role == "AXLink")
}

/// The same for a place found by looking: `target` is how the request
/// describes it, such as "the green Deploy button".
func isRiskyTarget(_ target: String) -> Bool {
    var name = words(target)
    while let first = name.first, ["the", "a", "an", "this", "that"].contains(first) { name.removeFirst() }
    while let last = name.last, ["button", "link", "icon"].contains(last) { name.removeLast() }
    // A color or a place can come before the name.
    return name.indices.contains { isRiskyName(name[$0...].joined(separator: " "), isLink: false) }
}

private func isRiskyName(_ label: String, isLink: Bool) -> Bool {
    // Composed, so that an "\u{F6}" made of two characters is the same letter.
    let name = words(label.precomposedStringWithCanonicalMapping)
    // Longer names are titles of rows and cards, not what a button does.
    guard !name.isEmpty, name.count <= 6 else { return false }
    let phrase = name.joined(separator: " ")
    if riskyNames.contains(phrase) { return true }
    // "Unsubscribe from this list" is a link that does it, "Deploy to
    // Kubernetes" one to an article: links count by their whole name.
    if !isLink, riskyOpenings.contains(where: { "\(phrase) ".hasPrefix("\($0) ") }) { return true }
    return riskyForeignWords.contains { containsPhrase(haystack: phrase, needle: $0) }
}

/// True when the request says the control's whole name: "click Share" has
/// chosen Share. A name Skyfall picked for "let the others see it" has not.
public func requestSpellsOut(task: String, element: Element) -> Bool {
    let name = words(element.label)
    guard !name.isEmpty else { return false }
    return containsPhrase(haystack: task, needle: name.joined(separator: " "))
}
