import Foundation
import Testing
@testable import SkyfallCore

/// Whole requests in Spanish: Languages/SpanishRequests.swift.
@Suite struct SpanishRequestTests {
    @Test("The frame is English, names and text stay as they were said", arguments: [
        ("Abre el correo del aviso de descubierto", "open the aviso de descubierto email"),
        ("Responde al correo de la factura y di pagaré el viernes", "reply to the factura email and say pagaré el viernes"),
        ("Contesta al correo de Priya y di que me parece bien", "reply to the email from Priya and say me parece bien"),
        ("¿Puedes abrir Mail y reenviar la factura a Tom?", "open Mail and forward the factura to Tom"),
        ("Escribe un correo a Ana con el asunto Comida que diga nos vemos a las dos",
            "write a new email to Ana with the subject Comida saying nos vemos a las dos"),
        ("Añade comprar pan y leche a mis recordatorios", "add comprar pan y leche to my reminders"),
        ("Recuérdame que tengo que llamar a Luis", "remind me to llamar a Luis"),
        ("Marca como hecho el recordatorio del dentista", "mark the dentista reminder as completed"),
        ("Crea una carpeta nueva que se llame Viajes", "create a new folder called Viajes"),
        ("Cámbiale el nombre a la carpeta de fotos por Verano", "rename the fotos folder to Verano"),
        ("Mueve el archivo de recibos a la papelera", "move the recibos file to the trash"),
        ("Pon 10115 en el campo de código postal y pulsa Guardar", "enter 10115 in the código postal field and press Guardar"),
        ("Apaga el wifi y el Bluetooth", "turn off wifi and Bluetooth"),
        ("Enséñame los ajustes de Sonido", "show me the Sonido settings"),
        ("Busca auriculares en esta tienda y luego abre los inalámbricos",
            "search this shop for auriculares and then open inalámbricos"),
        ("Ábrelo", "open it"), ("Reenvíaselo a Ana", "forward it to Ana"), ("Haz clic aquí", "click here"),
        ("Pulsa este botón", "click this button"),
    ])
    func frame(said: String, english: String) {
        #expect(requestInEnglish(said) == english)
    }

    @Test("What is to be written is never translated or split", arguments: [
        ("Escribe hola y abre la puerta", "hola"), ("Añade abrir una cuenta a mis recordatorios", "abrir una cuenta"),
        ("Crea una nota que diga borrar el correo de Ana", "borrar el correo de Ana"),
        ("Responde al correo de Luis y di que no, gracias", "no, gracias"),
    ])
    func textStays(said: String, text: String) {
        #expect(requestInEnglish(said).contains(text), "\(requestInEnglish(said))")
    }

    @Test("Questions are answered in the language they were asked in", arguments: [
        "¿Cuál es el total de esta factura?", "¿Qué dice este correo?", "Explícame esta página", "¿Cuánto cuesta el envío?",
    ])
    func questions(said: String) {
        #expect(requestInEnglish(said) == said)
        #expect(asksForWords(said))
    }

    @Test("Every English request, and its words, come back as they are")
    func english() throws {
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
        for text in said {
            #expect(requestInEnglish(text) == text, "\(text)")
            #expect(words(text) == spokenAsIs(text), "\(text)")
        }
    }

    @Test("A button is read by its English name, a title by its own", arguments: [
        ("Reenviar", "Forward"), ("Marcar como completado", "Mark as completed"), ("Añadir al carrito", "Add to cart"),
        ("Nueva nota", "New note"), ("Mensaje nuevo", "New message"), ("Cambiar nombre", "Rename"),
        ("Aviso de descubierto", "Aviso de descubierto"), ("Lista de la compra", "Lista de la compra"),
        ("Send", "Send"), ("La La Land", "La La Land"), ("Con", "Con"),
    ])
    func buttons(label: String, read: String) {
        let element = Element(id: "1", role: "AXButton", label: label, x: 0, y: 0, width: 10, height: 10, enabled: true)
        #expect(element.forModel.label == read)
    }

    @Test("What the speaker took back is gone", arguments: [
        ("Abre Safari, no, abre Notas", "abre Notas"), ("Abre Mail, perdón, Notas", "Abre Notas"),
        ("Abre Safari, no espera, abre Mail", "abre Mail"), ("Haz clic en Siguiente, no, Atrás", "Haz clic en Atrás"),
        ("Abre Mail y pulsa Responder, mejor Reenviar", "Abre Mail y pulsa Reenviar"),
        ("Mejor abre el Calendario", "abre el Calendario"),
    ])
    func corrections(said: String, meant: String) {
        #expect(withoutCorrectedPart(said) == meant)
    }

    @Test("These take nothing back", arguments: [
        "Escribe no, gracias", "Pulsa No", "Responde al correo de Ana y di que no, mejor mañana",
        "Abre la nota de mejor precio", "Crea una nota que diga perdón, llego tarde", "Busca el mejor restaurante",
    ])
    func noCorrection(said: String) {
        #expect(withoutCorrectedPart(said) == said)
    }

    @Test("The control under the mouse")
    func pointing() {
        for said in ["Haz clic aquí", "Pulsa este botón", "Haz clic en esto"] { #expect(pointerRequest(said) == .click, "\(said)") }
        for said in ["¿Qué es esto?", "¿Qué hace este botón?", "Para qué sirve esto", "¿Qué hay debajo del ratón?"] {
            #expect(pointerRequest(said) == .describe, "\(said)")
        }
        for said in ["Haz clic en este correo", "¿Qué es esta factura?", "Abre esto"] { #expect(pointerRequest(said) == nil, "\(said)") }
    }

    @Test("Deleting, sending and paying still ask first", arguments: [
        ("Borra la nota de la compra", "Eliminar"), ("Envía el correo a Ana", "Enviar"), ("Vacía la papelera", "Vaciar papelera"),
    ])
    func safety(said: String, label: String) {
        #expect(needsConfirmation(task: said, label: label))
        #expect(needsConfirmation(task: requestInEnglish(said), label: label))
    }

    @Test("Numbers said in words", arguments: [
        ("Pulsa el siete.", "press 7"), ("Pulsa 7", "press 7"), ("Suma siete y cuatro", "add 7 and 4"),
        ("Suma treinta y dos y cinco", "add 32 and 5"), ("Abre la calculadora y suma dos y dos", "open calculadora and add 2 and 2"),
        ("Acerca el Zoom.", "zoom in"),
    ])
    func numbers(said: String, english: String) {
        #expect(requestInEnglish(said) == english)
    }

    @Test("Changing, signing out and what is to be said", arguments: [
        ("Cambia el idioma a inglés", "change the idioma to inglés"),
        ("Cambia el nombre de la carpeta Fotos a Viaje", "rename the folder Fotos to Viaje"),
        ("Cierra sesión", "sign out"),
        ("Sal de la cuenta", "sign out"),
        ("Responde a todos diciendo gracias", "reply to todos and say gracias"),
        ("Dile a Pedro que llego tarde", "send a message to Pedro saying llego tarde"),
        ("Borra todos los correos de Hacienda", "delete all the emails from Hacienda"),
        ("Quita a Luis del evento", "remove Luis from the evento"),
        ("Copia el texto y pégalo en Notas", "copy the texto and paste it in Notas"),
    ])
    func everyday(said: String, english: String) { #expect(requestInEnglish(said) == english) }

    @Test("Usted and vos", arguments: [
        ("Haga clic en Aceptar y cierre la ventana", "click Aceptar and close the window"),
        ("Envíe el correo", "send the email"),
        ("Pulse Intro", "press return"),
        ("Pulse el botón Aceptar", "click Aceptar"),
        ("Abrí Safari", "open Safari"),
        ("Hacé clic en Guardar", "click Guardar"),
        // What is to be written, not a second request.
        ("Escribe un correo a Ana que diga que venga y envíe el informe", "write a new email to Ana saying venga y envíe el informe"),
    ])
    func formal(said: String, english: String) { #expect(requestInEnglish(said) == english) }

    @Test("What is under the mouse is described in Spanish")
    func described() {
        let button = Element(id: "1", role: "AXButton", label: "Compartir", x: 0, y: 0, width: 10, height: 10, enabled: true)
        let control = PointedControl(element: button, kind: "botón", help: "Enviar una copia", appName: "Notas", pid: 1)
        #expect(Language.description(of: control, asked: "¿Qué hace esto?") == "Esto es «Compartir» (botón), en Notas. Enviar una copia.")
        #expect(Language.description(of: control, asked: "What is this?") == control.spokenDescription)
    }

    @Test("A question repeats the request as it was said")
    func quoted() {
        let question = unsureQuestion(requestInEnglish("Haz clic en la foto del gato"))
        #expect(quoting("Haz clic en la foto del gato.", in: question).contains("\u{201C}Haz clic en la foto del gato\u{201D}"))
        #expect(quoting("Abre eso", in: "Which app did you mean?") == "Which app did you mean?")
    }
}
