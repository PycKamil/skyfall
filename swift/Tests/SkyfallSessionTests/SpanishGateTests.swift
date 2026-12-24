import Testing
@testable import SkyfallSession

/// Spoken Spanish before it becomes a request.
@Suite struct SpanishGateTests {
    @Test("Hesitations alone are no request", arguments: ["Vale.", "A ver...", "Bueno, pues", "Eh", "Sí, vale", "Venga"])
    func fillers(said: String) { #expect(RequestGate.isFiller(said)) }

    @Test("They come off the front of one")
    func preamble() {
        #expect(RequestGate.stripPreamble("Vale, abre Safari") == "abre Safari")
        #expect(RequestGate.stripPreamble("Bueno, a ver, escribe Hola Ana.") == "escribe Hola Ana.")
        #expect(RequestGate.stripPreamble("Bien hecho") == "hecho")
        #expect(RequestGate.stripPreamble("Abre Notas") == "Abre Notas")
    }

    @Test("Half a sentence waits for the rest", arguments: [
        "Abre la", "Responde al correo de", "Añade leche a mis", "Crea una nota que", "Abre Mail y",
    ])
    func fragments(said: String) { #expect(RequestGate.isFragment(said)) }

    @Test("A whole one does not", arguments: [
        "Abre Safari", "Apaga el wifi", "Responde al correo de Ana", "Borra la nota de la compra", "Ciérralo", "Haz clic en Guardar",
        "Baja",
    ])
    func complete(said: String) {
        #expect(!RequestGate.isFragment(said))
    }

    @Test("Spanish words at the end of an English request hold nothing back")
    func englishEndings() {
        for said in ["Open the page about Los", "Show me photos of LA", "Open the note from Su"] {
            #expect(!RequestGate.isFragment(said), "\(said)")
        }
    }

    @Test("Yes and no")
    func answers() {
        #expect(RequestGate.isAnswer("Sí"))
        #expect(RequestGate.isGoAhead("De acuerdo."))
        #expect(RequestGate.isGoAhead("Está bien"))
        #expect(RequestGate.isNegative("No, mejor no"))
        #expect(RequestGate.isStop("Para"))
    }

    @Test("The model starts early on what is already a request")
    func early() {
        for said in ["Abre el correo de la factura", "Apaga el Bluetooth", "Marca el recordatorio como hecho"] {
            #expect(isCompleteRequest(said), "\(said)")
        }
        #expect(!isCompleteRequest("Abre"))
    }
}
