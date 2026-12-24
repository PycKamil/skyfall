import Foundation

// ---------------------------------------------------------------------------
// Whole requests in Spanish, for the planner: see Requests.swift
//
// Patterns are written without accents and compared with the request without
// them, letter by letter, so "añade" and "anade" are one word and what is
// taken over keeps its own spelling.
// ---------------------------------------------------------------------------

/// The request, and the same text in lower case without accents. Both have
/// the same length, so a place in one is a place in the other.
private struct Said {
    let text: NSString
    let plain: NSString

    init(_ text: String) {
        let text = text.precomposedStringWithCanonicalMapping
        self.text = text as NSString
        plain = text.reduce(into: "") { result, character in
            let own = String(character)
            let bare = own.lowercased().folding(options: .diacriticInsensitive, locale: nil)
            result += bare.utf16.count == own.utf16.count ? bare : own
        } as NSString
    }

    private init(text: NSString, plain: NSString) { (self.text, self.plain) = (text, plain) }

    func part(_ range: NSRange) -> Said {
        Said(text: text.substring(with: range) as NSString, plain: plain.substring(with: range) as NSString)
    }

    func from(_ start: Int) -> Said { part(NSRange(location: start, length: text.length - start)) }
    func upTo(_ end: Int) -> Said { part(NSRange(location: 0, length: end)) }

    var string: String { text as String }
    var isEmpty: Bool { plain.trimmingCharacters(in: Said.edges).isEmpty }
    var words: [String] {
        plain.components(separatedBy: CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-")).inverted)
            .filter { !$0.isEmpty }
    }

    static let edges = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ".,;:!?¿¡"))

    func trimmed() -> Said {
        var start = 0, end = plain.length
        func isEdge(_ index: Int) -> Bool {
            UnicodeScalar(plain.character(at: index)).map(Said.edges.contains) ?? false
        }
        while start < end, isEdge(start) { start += 1 }
        while end > start, isEdge(end - 1) { end -= 1 }
        return part(NSRange(location: start, length: end - start))
    }

    /// The groups of a pattern that fits; an optional group that is not there is nil.
    func match(_ regex: NSRegularExpression) -> [Said?]? {
        guard let found = regex.firstMatch(in: plain as String, range: NSRange(location: 0, length: plain.length))
        else { return nil }
        return (0..<found.numberOfRanges).map { index in
            let range = found.range(at: index)
            return range.location == NSNotFound ? nil : part(range)
        }
    }
}

private func regex(_ pattern: String) -> NSRegularExpression {
    try! NSRegularExpression(pattern: pattern)
}

/// One verb: how it is asked for ("abre", "abra", "abreme"), and how it is
/// after "puedes" ("abrir").
private struct Verb {
    var english: String
    var orders: [String]
    var infinitives: [String]
    /// "Abra", "abrí", to people who say usted or vos. "Que venga y envíe el
    /// informe" has them too, so these start a request, and a second one only
    /// after another of them. "Archive" and "move" are English first.
    var formal: [String] = []
}

private let verbs: [Verb] = [
    Verb(english: "open", orders: ["abre", "abreme", "inicia", "lanza"], infinitives: ["abrir", "abrirme", "iniciar", "lanzar"], formal: ["abra", "abrame", "abri", "inicie", "lance"]),
    Verb(english: "show me", orders: ["ensename", "muestrame", "ensena", "muestra"], infinitives: ["ensenarme", "mostrarme", "ensenar", "mostrar", "ver"], formal: ["muestreme", "muestre", "mostrame", "mostra"]),
    Verb(english: "go to", orders: ["ve", "vete", "entra", "llevame"], infinitives: ["ir", "entrar", "llevarme"], formal: ["vaya", "entre", "lleveme"]),
    Verb(english: "close", orders: ["cierra"], infinitives: ["cerrar"], formal: ["cierre", "cerra"]),
    Verb(english: "click", orders: ["haz", "clica", "pincha", "toca", "dale"], infinitives: ["hacer", "clicar", "pinchar", "tocar", "darle"], formal: ["haga", "hace", "toque", "dele"]),
    Verb(english: "press", orders: ["pulsa", "presiona", "aprieta", "oprime"], infinitives: ["pulsar", "presionar", "apretar", "oprimir"], formal: ["pulse", "presione", "apreta"]),
    Verb(english: "select", orders: ["selecciona"], infinitives: ["seleccionar"], formal: ["seleccione"]),
    Verb(english: "choose", orders: ["elige", "escoge"], infinitives: ["elegir", "escoger"], formal: ["elija", "escoja", "elegi"]),
    Verb(english: "turn on", orders: ["enciende", "activa", "habilita", "conecta"], infinitives: ["encender", "activar", "habilitar", "conectar"], formal: ["encienda", "prende", "prenda", "encende"]),
    Verb(english: "turn off", orders: ["apaga", "desactiva", "deshabilita", "desconecta"], infinitives: ["apagar", "desactivar", "deshabilitar", "desconectar"], formal: ["apague", "desactive"]),
    Verb(english: "enter", orders: ["pon", "ponme", "introduce", "mete", "rellena", "completa"], infinitives: ["poner", "introducir", "meter", "rellenar", "completar"], formal: ["ponga", "introduzca", "rellene"]),
    Verb(english: "type", orders: ["escribe", "escribeme", "teclea"], infinitives: ["escribir", "teclear"], formal: ["escriba", "teclee", "escribi"]),
    Verb(english: "say", orders: ["di", "dile", "diles"], infinitives: ["decir", "decirle"], formal: ["diga", "digale"]),
    Verb(english: "write", orders: ["redacta", "prepara"], infinitives: ["redactar", "preparar"], formal: ["redacte"]),
    Verb(english: "reply to", orders: ["responde", "respondele", "contesta", "contestale"], infinitives: ["responder", "responderle", "contestar", "contestarle"], formal: ["responda", "respondale", "conteste", "contestele"]),
    Verb(english: "forward", orders: ["reenvia", "reenviale"], infinitives: ["reenviar", "reenviarle"], formal: ["reenvie", "reenviele"]),
    Verb(english: "send", orders: ["envia", "enviale", "manda", "mandale"], infinitives: ["enviar", "enviarle", "mandar", "mandarle"], formal: ["envie", "enviele", "mande", "mandele"]),
    Verb(english: "add", orders: ["anade", "anademe", "agrega", "apunta", "anota", "incluye", "invita"], infinitives: ["anadir", "agregar", "apuntar", "anotar", "incluir", "invitar"], formal: ["anada", "agregue", "apunte", "anote", "incluya"]),
    Verb(english: "remind me to", orders: ["recuerdame"], infinitives: ["recordarme"], formal: ["recuerdeme", "recordame"]),
    Verb(english: "create", orders: ["crea", "creame"], infinitives: ["crear", "crearme"], formal: ["cree"]),
    Verb(english: "delete", orders: ["borra", "elimina"], infinitives: ["borrar", "eliminar"], formal: ["borre", "elimine"]),
    Verb(english: "remove", orders: ["quita"], infinitives: ["quitar"], formal: ["quite"]),
    Verb(english: "archive", orders: ["archiva"], infinitives: ["archivar"]),
    Verb(english: "move", orders: ["mueve", "traslada", "arrastra", "tira"], infinitives: ["mover", "trasladar", "arrastrar", "tirar"], formal: ["mueva", "traslade", "arrastre"]),
    Verb(english: "rename", orders: ["renombra"], infinitives: ["renombrar"], formal: ["renombre"]),
    Verb(english: "change", orders: ["cambia", "cambiale"], infinitives: ["cambiar", "cambiarle"], formal: ["cambie", "cambiele"]),
    Verb(english: "name", orders: ["ponle"], infinitives: ["ponerle"], formal: ["pongale"]),
    Verb(english: "mark", orders: ["marca"], infinitives: ["marcar"], formal: ["marque"]),
    Verb(english: "search for", orders: ["busca", "buscame"], infinitives: ["buscar", "buscarme"], formal: ["busque", "busqueme"]),
    Verb(english: "find", orders: ["encuentra"], infinitives: ["encontrar"], formal: ["encuentre", "encontra"]),
    Verb(english: "save", orders: ["guarda"], infinitives: ["guardar"], formal: ["guarde"]),
    Verb(english: "share", orders: ["comparte"], infinitives: ["compartir"], formal: ["comparta", "comparti"]),
    Verb(english: "print", orders: ["imprime"], infinitives: ["imprimir"], formal: ["imprima", "imprimi"]),
    Verb(english: "export", orders: ["exporta"], infinitives: ["exportar"], formal: ["exporte"]),
    Verb(english: "import", orders: ["importa"], infinitives: ["importar"]),
    Verb(english: "duplicate", orders: ["duplica"], infinitives: ["duplicar"], formal: ["duplique"]),
    Verb(english: "copy", orders: ["copia"], infinitives: ["copiar"], formal: ["copie"]),
    Verb(english: "attach", orders: ["adjunta"], infinitives: ["adjuntar"], formal: ["adjunte"]),
    Verb(english: "assign", orders: ["asigna"], infinitives: ["asignar"]),
    Verb(english: "buy", orders: ["compra"], infinitives: ["comprar"], formal: ["compre"]),
    Verb(english: "pay", orders: ["paga"], infinitives: ["pagar"], formal: ["pague"]),
    Verb(english: "publish", orders: ["publica"], infinitives: ["publicar"], formal: ["publique"]),
    Verb(english: "sum", orders: ["suma"], infinitives: ["sumar"]),
    Verb(english: "mute", orders: ["silencia"], infinitives: ["silenciar"], formal: ["silencie"]),
    Verb(english: "play", orders: ["reproduce"], infinitives: ["reproducir"], formal: ["reproduzca"]),
    Verb(english: "scroll", orders: ["baja", "sube", "desplazate"], infinitives: ["bajar", "subir", "desplazarte"]),
    Verb(english: "accept", orders: ["acepta"], infinitives: ["aceptar"], formal: ["acepte"]),
    Verb(english: "reject", orders: ["rechaza"], infinitives: ["rechazar"], formal: ["rechace"]),
    Verb(english: "download", orders: ["descarga", "descargame"], infinitives: ["descargar"], formal: ["descargue"]),
    Verb(english: "uninstall", orders: ["desinstala"], infinitives: ["desinstalar"], formal: ["desinstale"]),
    Verb(english: "empty", orders: ["vacia"], infinitives: ["vaciar"], formal: ["vacie"]),
    Verb(english: "minimize", orders: ["minimiza"], infinitives: ["minimizar"], formal: ["minimice"]),
    Verb(english: "sort", orders: ["ordena"], infinitives: ["ordenar"], formal: ["ordene"]),
    Verb(english: "paste", orders: ["pega"], infinitives: ["pegar"], formal: ["pegue"]),
    Verb(english: "reload", orders: ["recarga", "actualiza"], infinitives: ["recargar", "actualizar"], formal: ["recargue", "actualice"]),
]

private let orders = Set(verbs.flatMap(\.orders))
private let infinitives = Set(verbs.flatMap(\.infinitives))
private let formals = Set(verbs.flatMap(\.formal))
/// "Compra y venta": these start a second request only with something after them.
private let nounsToo: Set<String> = ["compra", "copia", "marca", "paga", "publica", "baja", "completa", "guarda", "entra", "activa", "descarga", "vacia"]

/// "(abre|abra|abrir)".
private func said(_ english: String...) -> String {
    let forms = verbs.filter { english.contains($0.english) }.flatMap { $0.orders + $0.infinitives + $0.formal }
    precondition(!forms.isEmpty)
    return "(?:" + forms.sorted { $0.count > $1.count }.joined(separator: "|") + ")"
}

// ---------------------------------------------------------------------------
// The thing a verb is about
// ---------------------------------------------------------------------------

private let determiners: [String: String] = [
    "el": "the", "la": "the", "los": "the", "las": "the", "un": "a", "una": "a", "unos": "some", "unas": "some",
    "mi": "my", "mis": "my", "este": "this", "esta": "this", "estos": "these", "estas": "these",
    "ese": "that", "esa": "that", "esos": "those", "esas": "those", "otro": "another", "otra": "another",
]
/// The kind of thing, when it is called by that and not by a name.
private let kinds: [String: String] = [
    "correo": "email", "correos": "emails", "mensaje": "message", "mensajes": "messages", "nota": "note", "notas": "notes",
    "evento": "event", "eventos": "events", "recordatorio": "reminder", "recordatorios": "reminders",
    "carpeta": "folder", "carpetas": "folders", "archivo": "file", "archivos": "files", "fichero": "file",
    "ficheros": "files", "documento": "document", "pagina": "page", "pestana": "tab", "ventana": "window",
    "incidencia": "issue", "incidencias": "issues", "enlace": "link", "boton": "button", "icono": "icon", "opcion": "option",
    "casilla": "checkbox", "menu": "menu", "campo": "field", "fila": "row", "elemento": "item", "papelera": "trash", "reunion": "meeting",
]
private let ordinals: [String: String] = [
    "primer": "first", "primero": "first", "primera": "first", "segundo": "second", "segunda": "second",
    "tercer": "third", "tercero": "third", "tercera": "third", "ultimo": "last", "ultima": "last",
]
private let pronouns: [String: String] = [
    "esto": "this", "eso": "that", "este": "this one", "esta": "this one", "ese": "that one", "esa": "that one",
    "aqui": "here", "todo": "everything",
]

/// "la nota de la compra" -> "the note de la compra"; "una carpeta nueva" ->
/// "a new folder". A name keeps its words.
private func thing(_ said: Said) -> String {
    let said = said.trimmed()
    if let whole = pronouns[said.plain as String] { return whole }
    var tokens = said.string.split(separator: " ").map(String.init)
    let plain = said.plain.components(separatedBy: " ").filter { !$0.isEmpty }
    guard tokens.count == plain.count else { return said.string }
    var front: [String] = []
    var index = 0
    if tokens.count > 2, ["todos", "todas"].contains(plain[0]), let determiner = determiners[plain[1]] {
        front = ["all", determiner]
        index = 2
    } else if tokens.count > 1, let determiner = determiners[plain[0]] {
        front.append(determiner)
        index = 1
    }
    if index < plain.count, let ordinal = ordinals[plain[index]] {
        front.append(ordinal)
        index += 1
    }
    let fresh: Set<String> = ["nuevo", "nueva", "nuevos", "nuevas"]
    if index + 1 < plain.count, fresh.contains(plain[index]) {
        front.append("new")
        index += 1
    } else if index + 1 < plain.count, fresh.contains(plain[index + 1]), front.first != nil || kinds[plain[index]] != nil {
        front.append("new")
        tokens.remove(at: index + 1)
    }
    // "Correo electrónico" is one word in English.
    if index + 1 < plain.count, plain[index] == "correo", tokens.count > index + 1, plain[index + 1] == "electronico" {
        tokens.remove(at: index + 1)
    }
    if index < plain.count, let kind = kinds[plain[index]], tokens[index].first?.isLowercase == true {
        tokens[index] = kind
    }
    if front.first == "a", let next = front.count > 1 ? front[1] : tokens[safe: index], "aeio".contains(next.lowercased().prefix(1)) {
        front[0] = "an"
    }
    let rest = tokens[index...].joined(separator: " ")
    if index < plain.count, kinds[plain[index]] != nil, let named = Said(rest).match(ofKind), let kind = named[1]?.string,
        let link = named[2]?.plain as String?, let what = named[3] {
        let words = what.string.split(separator: " ")
        if link == "con" { return (front + [kind, "with", what.string]).joined(separator: " ") }
        if link == "sobre" { return (front + [kind, "about", what.string]).joined(separator: " ") }
        // "El correo de Priya", who sent it.
        if link == "de", mailKinds.contains(kind), words.allSatisfy({ $0.first?.isUppercase == true }) {
            return (front + [kind, "from", what.string]).joined(separator: " ")
        }
        if words.count <= 5 { return (front + [what.string, kind]).joined(separator: " ") }
    }
    return (front + [rest]).joined(separator: " ")
}
/// "factura" and "email", in "email de la factura".
private let ofKind = regex("^(\\S+) (del|de|sobre|con)(?: (?:la|el|los|las))? (.+)$")
private let mailKinds: Set<String> = ["email", "emails", "message", "messages"]

/// Without "el", "la": for a switch, a page or a control, which go by name.
private func name(_ said: Said) -> String {
    let said = said.trimmed()
    if pronouns[said.plain as String] != nil || said.match(pointed) != nil { return thing(said) }
    guard let found = said.match(nameRegex), let rest = found[1] else { return said.string }
    return rest.string
}
/// "Este botón", under the mouse.
private let pointedControl = "(?:este|esta|ese|esa) (?:boton|icono|enlace|pestana|casilla|opcion|menu|campo|fila|elemento)"
private let pointed = regex("^\(pointedControl)$")
private let nameRegex = regex("^(?:(?:el|la|los|las) )(.+)$")

extension Array {
    fileprivate subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}

// ---------------------------------------------------------------------------
// One part of a request
// ---------------------------------------------------------------------------

private struct Rule {
    var pattern: NSRegularExpression
    var english: @Sendable ([Said?]) -> String?

    init(_ pattern: String, _ english: @escaping @Sendable ([Said?]) -> String?) {
        self.pattern = regex(pattern)
        self.english = english
    }
}

private func thing(_ said: Said?) -> String { said.map { thing($0) } ?? "" }
private func name(_ said: Said?) -> String { said.map { name($0) } ?? "" }
private func text(_ said: Said?) -> String { said?.trimmed().string ?? "" }

/// What is switched on and off; "quita" is "remove" for anything else.
private let switchable = "(?:sonido|sonidos|silencio|modo|wifi|wi-fi|bluetooth|notificaciones|avisos|alertas|microfono|camara|ubicacion|localizacion|subtitulos|vibracion|desplazamiento|correccion|vpn|airdrop|zoom)"
private let article = "(?:(?:el|la|los|las) )?"
private let field = "(?:campo|casilla|cuadro|caja)"
private let finished = "(?:completad[oa]|hech[oa]|terminad[oa]|completo)"
private let ofThe = "(?:de la |de los |de las |del |de )"

/// Speech is written "siete" as often as "7".
private let numbers: [String: String] = {
    let small = [
        "cero", "uno", "dos", "tres", "cuatro", "cinco", "seis", "siete", "ocho", "nueve", "diez", "once", "doce", "trece",
        "catorce", "quince", "dieciseis", "diecisiete", "dieciocho", "diecinueve", "veinte", "veintiuno", "veintidos",
        "veintitres", "veinticuatro", "veinticinco", "veintiseis", "veintisiete", "veintiocho", "veintinueve",
    ]
    var found = Dictionary(uniqueKeysWithValues: small.enumerated().map { ($1, String($0)) })
    for (index, ten) in ["treinta", "cuarenta", "cincuenta", "sesenta", "setenta", "ochenta", "noventa"].enumerated() {
        found[ten] = String((index + 3) * 10)
        for unit in 1...9 { found["\(ten) y \(small[unit])"] = String((index + 3) * 10 + unit) }
    }
    return found
}()
private let number = "(\\d+|" + numbers.keys.sorted { $0.count > $1.count }.joined(separator: "|") + ")"
private func digits(_ said: Said?) -> String { numbers[(said?.plain ?? "") as String] ?? text(said) }

/// The first that fits is it: from the most telling to the plain verbs.
private let rules: [Rule] = [
    // "Enter 10115 in the postcode field"
    Rule("^\(said("enter", "type", "add")) (.+) en \(article)\(field) \(ofThe)?(.+)$") {
        "enter \(text($0[1])) in the \(name($0[2])) field"
    },
    Rule("^\(said("enter")) \(article)\(field) \(ofThe)?(.+?) con (.+)$") { "fill in the \(name($0[1])) field with \(text($0[2]))" },
    Rule("^\(said("enter", "type")) (.+) en la barra de direcciones$") { "enter \(text($0[1])) in the address bar" },
    // Mail. "Escribe un correo a Ana con el asunto Comida que diga hola"
    Rule(
        "^(\(said("type", "write", "create", "send"))) (?:un |una |el )?(nuevo )?(?:correo|email|e-mail|mail|mensaje)(?: electronico)?( nuevo)?"
            + " (?:a|para) (.+?)(?: con (?:el |un )?(?:asunto|titulo)(?: de)? (.+?))?(?: (?:que diga|que ponga|diciendo|diciendole)(?: que)? (.+))?$"
    ) { found in
        let sends = said("send").contains("(?:\(found[1]!.plain)|") || ["envia", "manda", "enviar", "mandar", "enviale", "mandale"].contains(found[1]!.plain as String)
        let fresh = found[2] != nil || found[3] != nil
        var english = sends ? "send " : "write "
        english += fresh || !sends ? "a new email to " : "an email to "
        english += text(found[4])
        if found[5] != nil { english += " with the subject " + text(found[5]) }
        if found[6] != nil { english += " saying " + text(found[6]) }
        return english
    },
    Rule("^\(said("reply to")) (?:a |al )(.+?)(?: (?:diciendo|diciendole|con)(?: que)? (.+))?$") { found in
        // "al correo": the article went with the "a".
        let what = found[0]!.plain.contains(" al ") && !(found[1]!.plain as String).hasPrefix("el ") ? "the " + thing(found[1]) : thing(found[1])
        return "reply to \(what)" + (found[2] == nil ? "" : " and say " + text(found[2]))
    },
    Rule("^\(said("reply to")) (?:a |al )(.+?) que (.+)$") { "reply to \(thing($0[1])) and say \(text($0[2]))" },
    Rule("^\(said("say")) (?:a |al )(\\S+(?: \\S+)?) que (.+)$") { "send a message to \(name($0[1])) saying \(text($0[2]))" },
    Rule("^\(said("forward")) (.+) (?:a|al|para) (.+)$") { "forward \(thing($0[1])) to \(name($0[2]))" },
    Rule("^\(said("say"))(?: que)? (.+)$") { "say \(text($0[1]))" },
    // Reminders, lists and carts
    Rule("^\(said("remind me to"))(?: que(?: tengo que)?)? (.+)$") { "remind me to \(text($0[1]))" },
    Rule("^\(said("add", "enter")) (.+) (?:a|en) (?:mis|los|la lista de) recordatorios$") { "add \(text($0[1])) to my reminders" },
    Rule("^\(said("add", "enter")) a (.+) como (.+)$") { "add \(name($0[1])) as an \(text($0[2]))" },
    Rule("^\(said("add", "enter")) (.+) (?:al|a la|en el|en la) (carrito|cesta|bolsa)(?: de la compra)?$") { "add \(thing($0[1])) to the \(text($0[2]))" },
    Rule("^\(said("add", "enter")) (?:a )?(.+) (?:al|a la|a los|a mi) ((?:lista|tabla|carpeta|album|evento|calendario|grupo|reunion)\\b.*)$") {
        "add \(thing($0[1])) to the \(text($0[2]))"
    },
    Rule("^\(said("remove")) a (.+) (?:del|de la) (.+)$") { "remove \(name($0[1])) from the \(text($0[2]))" },
    // A name or words for something new
    Rule(
        "^\(said("create", "add", "click", "type", "write", "open")) (.+?),? (?:llamad[oa]|titulad[oa]|que se llame|con el (?:nombre|titulo)(?: de)?) (.+)$"
    ) { found in "create \(thing(found[1])) called \(text(found[2]))" },
    Rule(
        "^\(said("create", "add", "click", "type", "write", "open")) (.+?),? (?:que diga|que ponga|con el texto|diciendo)(?: que)? (.+)$"
    ) { found in "create \(thing(found[1])) that says \(text(found[2]))" },
    Rule("^\(said("create", "add", "click", "write")) ((?:(?:un|una|otro|otra) )?(?:nuev[oa] \\S+|\\S+ nuev[oa]))$") { "create \(thing($0[1]))" },
    // Names and places of files
    Rule("^\(said("rename", "change", "name")) (?:el |de )?nombre (?:de |a )?(.+) (?:a|por) (.+)$") { found in
        let what = found[1]!.plain.hasPrefix("l ") ? thing(Said("el " + found[1]!.string.dropFirst(2))) : thing(found[1])
        return "rename \(what) to \(text(found[2]))"
    },
    Rule("^\(said("rename")) (.+) (?:a|como|por) (.+)$") { "rename \(thing($0[1])) to \(text($0[2]))" },
    Rule("^\(said("change")) (?!a |al )(.+) (?:a|al|por) (.+)$") { "change \(thing($0[1])) to \(text($0[2]))" },
    Rule("^\(said("change")) (?!a |al )((?:el|la|los|las|mi|mis|este|esta) .+)$") { "change \(thing($0[1]))" },
    Rule("^(?:cierra|cerrar|cierre|cerra) (?:la |mi )?sesion$") { _ in "sign out" },
    Rule("^(?:sal|salir|salga|salte|salirme) de (?:la|mi) (?:cuenta|sesion)$") { _ in "sign out" },
    Rule("^\(said("move", "enter", "send")) (.+) (?:a|en) la (?:papelera|basura)$") { "move \(thing($0[1])) to the trash" },
    Rule("^\(said("move")) (.+) (?:a|al|hasta|hacia) (.+)$") { "move \(thing($0[1])) to \(thing($0[2]))" },
    Rule("^\(said("mark")) como \(finished) (.+)$") { "mark \(thing($0[1])) as completed" },
    Rule("^\(said("mark")) (.+) como \(finished)$") { "mark \(thing($0[1])) as completed" },
    Rule("^\(said("mark")) (.+) como (.+)$") { "mark \(thing($0[1])) as \(text($0[2]))" },
    // Settings, menus and switches
    Rule("^\(said("open", "show me", "go to"))(?: a| en)? (?:los )?(?:ajustes|preferencias|la configuracion|configuracion) \(ofThe)(.+)$") { found in
        let app = found[1]!.plain as String
        guard app != "sistema", app != "mac" else { return nil }
        let shows = verbs.first { $0.english == "show me" }!
        let first = found[0]!.words[0]
        return (shows.orders + shows.infinitives + shows.formal).contains(first)
            ? "show me the \(text(found[1])) settings" : "open the \(text(found[1])) settings"
    },
    Rule("^\(said("open", "show me")) (?:el )?menu (?:de )?(.+)$") { "open the \(name($0[1])) menu" },
    // The Mac itself is shut down, not switched.
    Rule("^\(said("turn on", "turn off")) (?:el |mi )?(?:mac|ordenador|equipo|portatil|macbook)$") { _ in nil },
    Rule("^\(said("turn off")) (.+)$") { "turn off \(name($0[1]))" },
    Rule("^\(said("turn on")) (.+)$") { "turn on \(name($0[1]))" },
    Rule("^\(said("remove")) (\(article)\(switchable)\\b.*)$") { "turn off \(name($0[1]))" },
    Rule("^(?:pon|poner|ponga) (\(article)\(switchable)\\b.*)$") { "turn on \(name($0[1]))" },
    Rule("^\(said("press")) (?:el |la )(?:boton|enlace|opcion|icono|pestana) (?:de |del )?(\\D.*)$") { "click \(name($0[1]))" },
    // The calculator
    Rule("^\(said("press")) (?:en )?(?:el |la tecla |el numero |el boton |la )?\(number)$") { "press \(digits($0[1]))" },
    Rule("^\(said("sum")) \(number) (?:y|mas|con) \(number)$") { "add \(digits($0[1])) and \(digits($0[2]))" },
    // Clicks. "Pulsa Intro" is a key: Commands.swift reads it.
    Rule("^\(said("click")) (?:doble clic|doble click) (?:en|sobre) (.+)$") { "double-click \(name($0[1]))" },
    Rule("^\(said("click")) (?:clic|click) (?:derecho|con el boton derecho) (?:en|sobre) (.+)$") { "right-click \(name($0[1]))" },
    Rule("^\(said("press", "select", "click")) (?:en |sobre )?(\(pointedControl)|esto|eso|aqui)$") {
        "click \(thing($0[1]))"
    },
    Rule("^\(said("click")) (?:clic|click) (?:justo )?aqui$") { _ in "click here" },
    Rule(
        "^(?:\(said("click")) (?:clic|click) (?:en|sobre)|\(said("click", "press")) (?:en|sobre)|(?:dale|darle|dele|pincha|toca|toque) (?:a|al|en)?)"
            + " (?:(?:el |la )?(?:boton|enlace|opcion|pestana|icono) (?:de |del )?)?(.+)$"
    ) { "click \(name($0[1]))" },
    // A shop's own search
    Rule("^\(said("search for")) (.+) en (?:esta|la) (?:tienda|web)$") { "search this shop for \(text($0[1]))" },
    Rule("^\(said("search for")) en (?:esta|la) (?:tienda|web) (.+)$") { "search this shop for \(text($0[1]))" },
    Rule("^\(said("go to")) (?:a |al |en )(.+)$") { "go to \(name($0[1]))" },
    Rule("^(?:asigna|asignar) (.+) a (.+)$") { "assign \(thing($0[1])) to \(name($0[2]))" },
    Rule("^\(said("send")) (.+) (?:a|al) (.+)$") { "send \(thing($0[1])) to \(name($0[2]))" },
    Rule("^\(said("export", "save")) (.+) (?:como|en|a) (.+)$") { found in
        "\((found[0]!.plain as String).hasPrefix("export") ? "export" : "save") \(thing(found[1])) as \(text(found[2]))"
    },
]

/// Verbs whose words after them stay whole when nothing above fits.
private let plainVerbs: Set<String> = [
    "open", "show me", "close", "select", "choose", "reply to", "forward", "send", "add", "create", "write", "delete", "remove",
    "archive", "move", "rename", "mark", "save", "share", "print", "export", "import", "duplicate", "copy", "attach",
    "assign", "buy", "pay", "publish", "mute", "play", "accept", "reject", "download", "uninstall", "empty", "minimize", "sort",
    "paste",
]
private let byForm: [String: String] = {
    var found: [String: String] = [:]
    for verb in verbs where plainVerbs.contains(verb.english) {
        for form in verb.orders + verb.infinitives + verb.formal { found[form] = verb.english }
    }
    return found
}()

/// "Ábrelo", "bórrala", "reenvíaselo a Ana".
private let withPronoun = regex("^([a-z]+?)(?:se)?(lo|la|los|las)(?: (a|al|en) (.+))?$")
private let verblessField = regex("^(.+) en \(article)\(field) \(ofThe)?(.+)$")

private func english(part: Said, commands: CommandWords) -> String? {
    let part = part.trimmed()
    for rule in rules {
        if let found = part.match(rule.pattern) { return rule.english(found) }
    }
    if let found = part.match(withPronoun), let form = found[1], let verb = byForm[form.plain as String] {
        let what = (found[2]!.plain as String).count == 2 ? "it" : "them"
        return "\(verb) \(what)" + (found[4].map { (found[3]!.plain == "en" ? " in " : " to ") + name($0) } ?? "")
    }
    if let command = commands.english(for: part.string) {
        // "Abre la nota" is about a note, not about an app called that.
        guard command.hasPrefix("open ") || command.hasPrefix("close "), let first = part.words.first, byForm[first] != nil,
            let space = part.plain.range(of: " ").location as Int?, space != NSNotFound
        else { return command }
        let what = thing(part.from(space + 1))
        let words = what.split(separator: " ").map(String.init)
        return [words[safe: 1], words.last].contains { $0.map { kinds.values.contains($0) || $0 == "new" || ordinals.values.contains($0) } == true }
            ? String(command.prefix { $0 != " " }) + " " + what : command
    }
    guard let first = part.words.first, let verb = byForm[first] else { return nil }
    let space = part.plain.range(of: " ").location
    guard space != NSNotFound else { return verb == "reply to" ? "reply" : verb }
    return "\(verb) \(thing(part.from(space + 1)))"
}

// ---------------------------------------------------------------------------
// The whole request
// ---------------------------------------------------------------------------

private let connector = regex(
    "(?:\\s*[,;.]\\s+(?:y\\s+)?|\\s+[ye]\\s+|\\s+(?=luego |despues |entonces ))(?:(luego|despues|entonces|a continuacion|por ultimo),?\\s+)?"
)

private func isQuoted(_ place: Int, in text: NSString) -> Bool {
    let before = text.substring(to: place)
    return before.count { $0 == "\"" } % 2 == 1
        || before.count { "\u{201C}\u{AB}".contains($0) } > before.count { "\u{201D}\u{BB}".contains($0) }
}

/// The parts and whether "then" stood before each. "Y" splits only before
/// another request: "añade pan y leche" is one.
private func parts(of said: Said) -> [(part: Said, then: Bool)] {
    var found: [(part: Said, then: Bool)] = []
    var start = 0, then = false
    let asksWithInfinitive = said.words.first.map(infinitives.contains) ?? false
    let asksFormally = said.words.first.map(formals.contains) ?? false
    let all = connector.matches(in: said.plain as String, range: NSRange(location: 0, length: said.plain.length))
    for (index, match) in all.enumerated() where match.range.location >= start {
        let end = match.range.location + match.range.length
        guard end < said.plain.length, !isQuoted(match.range.location, in: said.text) else { continue }
        let rest = said.from(end)
        let restWords = rest.words
        guard let first = restWords.first else { continue }
        let before = said.part(NSRange(location: start, length: match.range.location - start))
        guard !before.isEmpty else { continue }
        // Up to the next connector.
        let next = all.dropFirst(index + 1).first.map { $0.range.location } ?? said.plain.length
        let chunk = said.part(NSRange(location: end, length: max(0, next - end)))
        // "Añade enviar la carta y llamar a Ana": what is to be written.
        let stem = first.replacingOccurrences(of: "(?:se)?(?:lo|la|los|las)$", with: "", options: .regularExpression)
        let isRequest = (orders.contains(first) || byForm[stem].map { _ in orders.contains(stem) } == true
            || (asksWithInfinitive && infinitives.contains(first))
            || (asksFormally && (formals.contains(first) || (byForm[stem] != nil && formals.contains(stem)))))
            && !(nounsToo.contains(first) && restWords.count < 2)
        let isField = chunk.match(verblessField) != nil && before.match(verblessField) != nil
        let isSwitch = before.words.first.map { word in
            verbs.contains { ["turn on", "turn off"].contains($0.english) && ($0.orders + $0.infinitives + $0.formal).contains(word) }
        } == true && chunk.words.count <= 3
        guard isRequest || isField || isSwitch else { continue }
        found.append((before, then))
        start = end
        then = match.range(at: 1).location != NSNotFound
    }
    found.append((said.from(start), then))
    return found
}

private func without(_ words: [String], before said: Said) -> Said {
    var said = said.trimmed()
    while let word = words.first(where: { said.plain.hasPrefix($0 + " ") || said.plain.hasPrefix($0 + ",") }) {
        said = said.from((word as NSString).length).trimmed()
    }
    return said
}

private func without(_ words: [String], after said: Said) -> Said {
    var said = said.trimmed()
    while let word = words.first(where: { said.plain.hasSuffix(" " + $0) }) {
        said = said.upTo(said.plain.length - (word as NSString).length).trimmed()
    }
    return said
}

private func plainPhrases(_ phrases: [String]) -> [String] {
    Set(phrases.map { Said($0).plain as String }).sorted { $0.count > $1.count }
}

private let openings = plainPhrases(Language.spanishCommands.openings + ["venga", "vale", "bueno", "a ver", "ahora", "ok", "skyfall"])
private let endings = plainPhrases(Language.spanishCommands.endings)

/// "Responde a todos diciendo gracias".
private let saysText = regex(" (?:diciendo|diciendole|que diga|que ponga|con el texto|a \\S+ que) ")

@Sendable func spanishRequestInEnglish(_ request: String) -> String? {
    let whole = without(openings, before: Said(request))
    guard let first = whole.words.first else { return nil }
    let stem = first.replacingOccurrences(of: "(?:se)?(?:lo|la|los|las)$", with: "", options: .regularExpression)
    guard orders.contains(first) || infinitives.contains(first) || formals.contains(first) || byForm[stem] != nil
        || Language.spanishCommands.english(for: whole.string) != nil
    else { return nil }
    var result = ""
    let all = parts(of: whole)
    for (index, item) in all.enumerated() {
        var part = item.part.trimmed()
        // Text to type or say keeps its "por favor" and "gracias".
        let types = part.words.first.map { ["escribe", "escribir", "escriba", "teclea", "teclear", "di", "dile", "decir"].contains($0) } ?? false
            || part.match(saysText) != nil
        if !types { part = without(endings, after: without(openings, before: part)) }
        let translated: String
        if let english = english(part: part, commands: Language.spanishCommands) {
            translated = english
        } else if index == 0 {
            return nil
        } else if let field = part.match(verblessField) {
            translated = "\(text(field[1])) in the \(name(field[2])) field"
        } else {
            translated = name(part)
        }
        result += index == 0 ? translated : (item.then ? " and then " : " and ") + translated
    }
    return result
}

// ---------------------------------------------------------------------------
// Words on buttons and in requests
// ---------------------------------------------------------------------------

private func terms(_ groups: [String: [String]]) -> [String: String] {
    var found: [String: String] = [:]
    for (english, spanish) in groups {
        for word in spanish {
            found[word] = english
            // As people type it. "Año" is no "ano".
            let bare = word.folding(options: .diacriticInsensitive, locale: nil)
            if !word.contains("ñ") { found[bare] = english }
        }
    }
    return found
}

extension Language {
    static let spanishRequests = RequestWords(
        english: spanishRequestInEnglish,
        terms: terms([
            "new": ["nuevo", "nueva", "nuevos", "nuevas"], "add": ["añadir", "añade", "agregar", "agrega"],
            "create": ["crear", "crea"], "open": ["abrir", "abre"], "close": ["cerrar", "cierra"],
            "delete": ["eliminar", "elimina", "borrar", "borra", "suprimir"], "remove": ["quitar", "quita"],
            "archive": ["archivar", "archiva"], "reply": ["responder", "responde", "contestar"],
            "forward": ["reenviar", "reenvía"], "send": ["enviar", "envía"], "save": ["guardar", "guarda"],
            "cancel": ["cancelar"], "search": ["buscar", "busca", "búsqueda", "buscador"], "share": ["compartir", "comparte"],
            "move": ["mover", "mueve", "trasladar", "traslada"], "rename": ["renombrar", "renombra"],
            "print": ["imprimir", "imprime"], "discard": ["descartar", "descarta"], "reset": ["restablecer", "restablece"],
            "publish": ["publicar"], "block": ["bloquear"], "leave": ["abandonar"], "mute": ["silenciar"],
            "mark": ["marcar"], "select": ["seleccionar", "selecciona"], "choose": ["elegir", "elige"],
            "show": ["mostrar", "muestra"], "hide": ["ocultar"], "enable": ["activar", "activa"],
            "disable": ["desactivar", "desactiva"], "allow": ["permitir"], "duplicate": ["duplicar"], "copy": ["copiar"],
            "paste": ["pegar"], "export": ["exportar"], "import": ["importar"], "attach": ["adjuntar"],
            "empty": ["vaciar"], "buy": ["comprar"], "pay": ["pagar"], "compose": ["redactar"], "edit": ["editar"],
            "completed": ["completado", "completada", "completados"], "trash": ["papelera", "basurero"],
            "settings": ["ajustes", "configuración", "preferencias"], "notifications": ["notificaciones"],
            "note": ["nota"], "notes": ["notas"], "email": ["correo"], "emails": ["correos"],
            "message": ["mensaje"], "messages": ["mensajes"], "reminder": ["recordatorio"], "reminders": ["recordatorios"],
            "event": ["evento"], "events": ["eventos"], "calendar": ["calendario"], "meeting": ["reunión"],
            "folder": ["carpeta"], "folders": ["carpetas"], "file": ["archivo", "fichero"], "files": ["archivos", "ficheros"],
            "page": ["página"], "tab": ["pestaña"], "window": ["ventana"], "app": ["aplicación"], "link": ["enlace"],
            "button": ["botón"], "field": ["campo"], "document": ["documento"], "issue": ["incidencia"], "issues": ["incidencias"],
            "conversation": ["conversación"], "photo": ["foto"], "photos": ["fotos"], "picture": ["imagen"], "menu": ["menú"],
            "subject": ["asunto"], "invitee": ["invitado", "invitada"], "invitees": ["invitados", "invitadas"],
            "cart": ["carrito"], "shop": ["tienda"], "basket": ["cesta"], "screen": ["pantalla"], "system": ["sistema"],
            "center": ["centrar"], "previous": ["anterior"], "next": ["siguiente"],
        ]),
        pairs: ["cambiar": ["nombre": "rename"]],
        fillers: [
            "el": "the", "la": "the", "los": "the", "las": "the", "un": "a", "una": "a", "de": "of", "del": "of",
            "en": "in", "con": "with", "y": "and", "al": "to", "para": "for", "mi": "my", "mis": "my", "como": "as",
            "que": "that", "por": "by", "sobre": "about", "este": "this", "esta": "this", "ese": "that", "esa": "that",
        ],
        ownFillers: ["los", "las", "una", "de", "del", "este", "ese", "sobre", "que"],
        followsNoun: ["nuevo", "nueva", "nuevos", "nuevas"],
        questions: [
            "qué", "cuál", "cuáles", "quién", "quiénes", "cuánto", "cuánta", "cuántos", "cuántas", "cuándo", "dónde", "cómo",
            "cuál", "explica", "explícame", "resume", "resúmeme", "describe", "dime", "cuéntame", "léeme",
        ],
        spoken: spanishSpeech
    )
}

// ---------------------------------------------------------------------------
// Spoken: Spoken.swift
// ---------------------------------------------------------------------------

private let aboutPointed = regex(
    "^(?:que (?:es|hace|hay)|para que (?:sirve|es)|como se llama|explicame|explica|dime que (?:es|hace))"
        + " (?:esto|eso|(?:este|esta|ese|esa)(?: (?:boton|icono|enlace|pestana|casilla|opcion|menu|campo|elemento|cosa))?"
        + "|(?:lo que hay )?(?:debajo del|bajo el) (?:raton|cursor|puntero)|lo que senalo)$"
)

private let spanishSpeech = SpokenWords(
    hesitations: [
        ["a", "ver"], ["y", "luego"], ["y", "entonces"], ["y", "después"], ["o", "sea"], ["de", "acuerdo"], ["muy", "bien"],
        ["vale"], ["bueno"], ["eh"], ["em"], ["ehm"], ["pues"], ["venga"], ["oye"], ["bien"], ["perfecto"], ["claro"],
        ["sí"], ["entonces"], ["mmm"], ["ajá"],
    ],
    hanging: [
        "el", "la", "los", "las", "un", "una", "unos", "unas", "mi", "mis", "tu", "tus", "su", "sus", "al", "del", "de",
        "a", "en", "con", "para", "por", "sobre", "que", "y", "e", "o", "como", "quiero", "necesito",
    ],
    goAheads: [
        "de acuerdo", "me parece bien", "está bien", "esta bien", "venga va", "hazlo ya", "sigue adelante", "por supuesto",
        "perfecto", "eso es",
    ],
    takesBack: [
        (["no", "quería", "decir"], true), (["no", "queria", "decir"], true), (["no", "quiero", "decir"], true),
        (["no", "espera"], true), (["espera", "no"], true), (["no", "perdón"], true), (["no", "perdon"], true),
        (["perdón", "no"], true), (["perdon", "no"], true), (["no", "digo"], true), (["no", "mejor"], true),
        (["mejor", "dicho"], true), (["quería", "decir"], false), (["queria", "decir"], false), (["quiero", "decir"], false),
        (["digo"], false), (["perdón"], false), (["perdon"], false), (["espera"], false), (["mejor"], false),
    ],
    isOrder: { word in
        let bare = word.folding(options: .diacriticInsensitive, locale: nil)
        if orders.contains(bare) { return true }
        return ["selas", "selos", "sela", "selo", "las", "los", "la", "lo"].contains { ending in
            bare.hasSuffix(ending) && orders.contains(String(bare.dropLast(ending.count)))
        }
    },
    points: ["pulsa", "haz", "clica", "pincha", "toca", "dale", "selecciona", "elige", "escoge", "presiona"],
    particles: [
        "haz": ["clic", "click", "doble", "en", "sobre"], "pulsa": ["en", "sobre"], "clica": ["en", "sobre"],
        "pincha": ["en", "sobre"], "toca": ["en", "sobre"], "presiona": ["en", "sobre"], "dale": ["a"],
        "ve": ["a", "al"], "vete": ["a", "al"], "entra": ["en", "a"], "cambia": ["a"],
    ],
    quotes: [
        "escribe", "escríbele", "escribele", "redacta", "dicta", "di", "dile", "responde", "respóndele", "respondele",
        "contesta", "contéstale", "contestale", "recuérdame", "recuerdame", "apunta", "anota",
    ],
    opensText: ["diciendo", "diga", "ponga", "llamado", "llamada", "titulado", "titulada", "llame"],
    beforePlainNo: ["con", "es", "son", "di", "dice", "o", "que", "de", "el", "la", "en", "si", "pero", "hay"],
    calledOff: [
        "nada", "déjalo", "dejalo", "olvídalo", "olvidalo", "para", "cancela", "cancélalo", "cancelalo", "no importa", "da igual",
    ],
    asksAboutPointed: { Said($0).trimmed().match(aboutPointed) != nil },
    describes: { control in
        // macOS names the kind in its own language, so no article fits it.
        let name = control.element.label
        var parts = [
            name.isEmpty
                ? "Esto (\(control.kind)) no tiene nombre en \(control.appName), así que no sé qué hace."
                : "Esto es «\(name)» (\(control.kind)), en \(control.appName)."
        ]
        if let help = control.help { parts.append(help.last.map { ".!?".contains($0) } == true ? help : help + ".") }
        if let on = control.element.on { parts.append(on ? "Está activado." : "Está desactivado.") }
        if !control.element.enabled { parts.append("Ahora no se puede usar.") }
        return parts.joined(separator: " ")
    }
)
