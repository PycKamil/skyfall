import Foundation
import Testing
@testable import SkyfallCore

/// Commands with the verb first, said in Spanish and read as the English ones.
@Suite struct SpanishCommandTests {
    @Test("A command in Spanish is the English one", arguments: [
        ("baja", Command.scroll(.down, amount: 1)), ("Baja un poco.", .scroll(.down, amount: 1)),
        ("baja mucho", .scroll(.down, amount: 5)), ("sube", .scroll(.up, amount: 1)),
        ("desplázate hacia abajo", .scroll(.down, amount: 1)), ("más", .repeatLast), ("otra vez", .repeatLast),
        ("nueva pestaña", .newTab), ("abre una pestaña nueva", .newTab), ("cierra la pestaña", .closeTab),
        ("siguiente pestaña", .nextTab), ("pestaña anterior", .prevTab), ("nueva ventana", .newWindow),
        ("cierra la ventana", .closeWindow(name: nil)), ("atrás", .back), ("adelante", .forward), ("recarga la página", .reload),
        ("deshaz", .undo), ("rehacer", .redo), ("copia", .copy), ("pega", .paste), ("corta", .cut),
        ("selecciona todo", .selectAll), ("guarda", .save), ("imprime", .print), ("acerca", .zoomIn), ("aleja", .zoomOut),
        ("tamaño real", .actualSize), ("busca", .find(text: "")), ("busca en esta página", .find(text: "")),
        ("encuentra factura", .find(text: "factura")),
        ("busca factura en esta página", .find(text: "factura")), ("busca en esta página factura", .find(text: "factura")),
        ("cierra Safari", .quitApp(name: "safari")), ("sal de Safari", .quitApp(name: "safari")),
        ("cierra el navegador", .quitApp(name: "navegador")), ("cierra la app", .quitApp(name: "")),
        ("para", .sessionControl(verb: "stop")), ("¡Detente!", .sessionControl(verb: "stop")),
        ("cancela", .sessionControl(verb: "stop")), ("Por favor, espera.", .sessionControl(verb: "stop")),
        ("dónde está el botón de enviar", .point(target: "el botón de enviar")),
    ])
    func commands(said: String, command: Command) {
        #expect(parseRequest(said) == .single(command))
        // As file names spell it: every accent in pieces.
        #expect(parseRequest(said.decomposedStringWithCanonicalMapping) == .single(command))
    }

    @Test("A key by the name it has in Spanish, or in English", arguments: [
        ("presiona Intro", "return"), ("pulsa la tecla Intro", "return"), ("presiona Enter", "return"),
        ("pulsa la tecla Escape", "escape"), ("presiona espacio", "space"), ("pulsa tabulador", "tab"),
        ("presiona borrar", "delete"), ("pulsa flecha abajo", "down"), ("presiona cmd+t", "cmd+t"), ("pulsa 7", "7"),
    ])
    func keys(said: String, key: String) throws {
        let combo = try #require(KeyCombo(machine: key))
        #expect(parseRequest(said) == .single(.press(combo)))
    }

    @Test("Opening an app, with the words people put around it", arguments: [
        ("abre Notas", "notas"), ("Abre la app de Notas.", "notas"), ("abre el navegador", "navegador"),
        ("Por favor, abre Safari", "safari"), ("abre Safari por favor", "safari"), ("¿Puedes abrir Safari?", "safari"),
        ("oye, quiero abrir Safari ya", "safari"), ("abre mi correo", "my correo"), ("ve a Safari", "safari"),
        ("cambia a Mail", "mail"), ("inicia Calculadora", "calculadora"),
    ])
    func opening(said: String, name: String) {
        #expect(parseRequest(said) == .openList(names: [name]))
    }

    private func steps(_ task: String, front: String? = nil) -> [String] {
        let args = ActArgs(
            task: task, treeFile: nil, image: nil, threshold: 0.9, noVision: true, shortlist: nil,
            model: URL(fileURLWithPath: "/usr/bin/true"), litertLib: nil, dispatchDir: nil
        )
        let app = front.flatMap { AppIndex.shared.resolve($0).singleApp }.map { FrontAppInfo(name: $0.name, bundleId: $0.bundleId) }
        return (instantPlan(args, elements: [], keymap: nil, frontApp: app)?.steps ?? []).map { step in
            switch step {
            case .open(let app): "open \(app.name)"
            case .press(let combo): combo.keys
            default: "other"
            }
        }
    }

    @Test("The apps of this Mac open and quit by their Spanish names")
    func macApps() {
        #expect(steps("abre Notas") == ["open Notes"])
        #expect(steps("Por favor, abre la calculadora.") == ["open Calculator"])
        // Whichever browser this Mac opens links with.
        let browser = AppIndex.shared.resolve("browser").singleApp?.name ?? "Safari"
        #expect(steps("abre el navegador") == ["open \(browser)"])
        #expect(steps("cierra Notas") == ["open Notes", "cmd+q"])
        #expect(steps("sal de Notas", front: "notes") == ["cmd+q"])
        #expect(requestsQuit(of: "Notes", task: "cierra Notas"))
        #expect(!requestsQuit(of: "Calculator", task: "cierra Notas"))
    }

    @Test("What names no app is left to the model", arguments: [
        "abre este correo", "abre la carpeta Descargas", "abre el archivo de ayer", "abre la nota de la compra",
        "abre youtube en Safari", "cierra el correo de Ana", "cierra este aviso", "ve a la siguiente página",
        "sal de pantalla completa",
    ])
    func noApp(said: String) {
        #expect(steps(said, front: "safari").isEmpty)
    }

    @Test("Text to type keeps its letters and its case")
    func typing() {
        #expect(parseRequest("escribe Hola Mundo") == .single(.type(text: "Hola Mundo")))
        #expect(parseRequest("Escribe ¿Cómo estás? por favor") == .single(.type(text: "¿Cómo estás? por favor")))
        #expect(typingPayload("escribe Hola Mundo") == "Hola Mundo")
        // A field is no text, and neither is something to write: the model is asked.
        for said in [
            "escribe en la barra de direcciones", "escribe un correo a Ana", "escribe la respuesta",
            "escribe algo gracioso", "escribe unas líneas para Ana", "escribe que llego tarde", "escribe otro párrafo",
            "escribe hola en el campo de notas", "busca en el cuadro de búsqueda",
        ] {
            #expect(parseRequest(said) == nil, "\(said)")
            #expect(Language.inEnglish(said) == said, "\(said)")
        }
    }

    @Test("An address, and a search on a site")
    func addresses() {
        func url(_ said: String) -> String? {
            guard case .single(.openURL(let url, _))? = parseRequest(said) else { return nil }
            return url
        }
        #expect(url("abre amazon.com")?.contains("amazon.com") == true)
        #expect(url("ve a youtube.com")?.contains("youtube.com") == true)
        #expect(url("busca gatos en YouTube")?.contains("youtube.com/results?search_query=gatos") == true)
        #expect(url("busca en Google recetas de pan")?.contains("google.com/search?q=recetas") == true)
        #expect(url("busca recetas de pan en internet")?.contains("google.com/search?q=recetas") == true)
        // The page's own search box, when it has one: not the instant layer.
        for query in ["tazas de café", "sal y pimienta"] {
            #expect(parseRequest("busca \(query)") == nil)
            #expect(isSearchRequest("busca \(query)"))
            #expect(typingPayload("busca \(query)") == query)
        }
        #expect(!isSearchRequest("busca factura en esta página"))
    }

    @Test("Two requests in one stay as they were said: the rules take them apart at \"and\" only", arguments: [
        "abre Safari y busca gatos", "abre Safari y Notas", "abre Notas, escribe hola", "abre la calculadora y suma 2 y 2",
        "cierra Safari y abre Notas", "escribe hola y pulsa intro", "escribe hola, pulsa intro", "busca gatos y abre el primero",
        "busca gatos en YouTube y luego abre el primero", "pulsa 7 y 8", "baja y recarga",
    ])
    func compounds(said: String) {
        #expect(Language.inEnglish(said) == said)
        #expect(parseRequest(said) == nil)
        #expect(typingPayload(said) == nil)
        #expect(!isSearchRequest(said))
    }

    @Test("What only looks like a command stays as it was said", arguments: [
        "para mañana", "para qué sirve esto", "baja el volumen", "sube el brillo", "copia el enlace", "guarda como PDF",
        "abre", "cierra", "más tarde", "espera el correo de Ana", "pega la imagen aquí abajo", "Acerca de Safari",
        "inicia sesión", "Cierra sesión.", "cierra la sesión de Ana", "cierra todo", "cierra todas las pestañas",
    ])
    func unchanged(said: String) {
        #expect(Language.inEnglish(said) == said)
        #expect(parseRequest(said) == nil)
    }

    @Test("English is read as before", arguments: [
        "open Safari", "Open Safari please", "scroll down", "close the tab", "search for red shoes", "type hello world",
        "press 7", "go back", "stop", "find invoice on this page", "show me the weather", "quit calculator",
        "Could you open Mail, please?", "type hello and press enter", "no",
    ])
    func english(said: String) {
        #expect(Language.inEnglish(said) == said)
    }

    @Test("Every English request of the benches comes back as it is")
    func benches() throws {
        func requests(_ file: String, _ list: String, _ key: String) throws -> [String] {
            let data = try Data(contentsOf: repoRoot().appendingPathComponent(file))
            let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
            return (json?[list] as? [[String: Any]] ?? []).compactMap { $0[key] as? String }
        }
        let said = try Set(
            requests("bench/natural/manifest.json", "entries", "command")
                + requests("bench/everyday/cases.json", "cases", "text")
                + requests("bench/voice/manifest.json", "entries", "command")
        )
        #expect(said.count >= 90)
        let spanish = Language.spanish.commands
        for text in said {
            #expect(Language.inEnglish(text) == text, "\(text)")
            // No polite word of Spanish is taken off an English request either.
            let lowered = text.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ".,!? "))
            #expect(!spanish.openings.contains { lowered.hasPrefix($0 + " ") || lowered.hasPrefix($0 + ",") }, "\(text)")
            #expect(!spanish.endings.contains { lowered.hasSuffix(" " + $0) }, "\(text)")
        }
    }

    @Test("The lists are written the way a request is compared, and say each thing once")
    func lists() {
        let commands = Language.spanish.commands
        #expect(commands.repeated.isEmpty, "\(commands.repeated)")
        var said = Array(commands.whole.keys) + commands.starts.map { $0.said }
        said += commands.around.flatMap { [$0.start, $0.end] }
        said += commands.openings + commands.endings
        for phrase in said {
            #expect(phrase == phrase.lowercased().precomposedStringWithCanonicalMapping, "\(phrase)")
            #expect(!phrase.contains("  "), "\(phrase)")
        }
        // Each one is something Grammar.swift reads.
        for english in Set(commands.whole.values) {
            #expect(parseRequest(english) != nil, "\(english)")
        }
    }
}
