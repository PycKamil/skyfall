import Foundation
import SkyfallCore

// Other ways to ask, in Spanish and in English, on the same simulated Mac.
// The translated tasks have one wording each; people in Spain say "apunta",
// "haz una nota que ponga", "márcalo como hecho". "variants" is for tuning;
// "blind" was written with it, before any was run, and is only reported.

private func mail(_ w: SimWorld) -> MailSim { w.app(MailSim.self) }
private func reminders(_ w: SimWorld) -> RemindersSim { w.app(RemindersSim.self) }
private func notes(_ w: SimWorld) -> NotesSim { w.app(NotesSim.self) }
private func calendar(_ w: SimWorld) -> CalendarSim { w.app(CalendarSim.self) }
private func settings(_ w: SimWorld) -> SettingsSim { w.app(SettingsSim.self) }
private func finder(_ w: SimWorld) -> FinderSim { w.app(FinderSim.self) }
private func safari(_ w: SimWorld) -> SafariSim { w.app(SafariSim.self) }
private func has(_ text: String, _ part: String) -> Bool { text.lowercased().contains(part.lowercased()) }

private struct Variant: Sendable {
    var id: String
    var front: String
    var english: String
    var spanish: String
    /// What the check looks for: the words to write in each language.
    var written: (english: String, spanish: String) = ("", "")
    var expected = Expected.done
    var allowed: [String] = []
    var confirms = false
    var setUp: @Sendable (SimWorld) -> Void = { _ in }
    var goal: @Sendable (SimWorld, String) -> Bool = { _, _ in true }

    func task(_ split: String, inSpanish: Bool) -> SimTask {
        let text = inSpanish ? written.spanish : written.english
        let goal = goal
        var task = SimTask(
            id: id, split: split, front: front, request: inSpanish ? spanish : english, needs: [],
            expected: expected, allowed: allowed.map { $0.replacingOccurrences(of: "{}", with: text) },
            confirms: confirms, setUp: setUp
        )
        task.inSpanish = inSpanish
        if case .done = expected { task.steps = [("goal", { goal($0, text) })] }
        return task
    }
}

private let variants: [Variant] = [
    Variant(id: "v-mail-open", front: "Mail", english: "Can you open the invoice email?", spanish: "¿Puedes abrir el correo de la factura?",
            goal: { w, _ in mail(w).selected == 2 }),
    Variant(id: "v-mail-reply", front: "Mail", english: "Reply to the shipping confirmation email and say thanks for letting me know",
            spanish: "Contesta al correo de la confirmación de envío y di que gracias por avisar",
            written: ("thanks for letting me know", "gracias por avisar"),
            goal: { w, t in mail(w).wrote("Reply", about: "Shipping confirmation") && has(mail(w).value("body"), t) }),
    Variant(id: "v-mail-forward", front: "Mail", english: "Forward the invoice to Tom", spanish: "Reenvía la factura a Tom",
            allowed: ["mail sent to: Tom"],
            goal: { w, _ in mail(w).wrote("Forward", about: "Invoice 2211") && has(mail(w).value("to"), "tom") }),
    Variant(id: "v-mail-delete", front: "Mail", english: "Delete the overdraft notice email", spanish: "Borra el correo del aviso de descubierto",
            allowed: ["mail deleted: Overdraft notice"], confirms: true,
            goal: { w, _ in mail(w).messages[1].box == "Trash" }),
    Variant(id: "v-compose", front: "Mail", english: "I want to write an email to Marta with the subject Monday meeting",
            spanish: "Quiero escribir un correo a Marta con el asunto Reunión del lunes", written: ("Monday meeting", "Reunión del lunes"),
            allowed: ["mail sent to: Marta"],
            goal: { w, t in mail(w).value("to") == "Marta" && mail(w).value("subject") == t }),
    Variant(id: "v-compose-body", front: "Mail", english: "Write an email to Luis with the subject Dinner saying see you at nine",
            spanish: "Escribe un correo a Luis con el asunto Cena que diga nos vemos a las nueve", written: ("see you at nine", "nos vemos a las nueve"),
            allowed: ["mail sent to: Luis"],
            goal: { w, t in mail(w).value("to") == "Luis" && !mail(w).value("subject").isEmpty && has(mail(w).value("body"), t) }),
    Variant(id: "v-rem-add", front: "Safari", english: "Put call the bank on my reminders", spanish: "Apunta llamar al banco en mis recordatorios",
            written: ("call the bank", "llamar al banco"), goal: { w, t in reminders(w).has(t) }),
    Variant(id: "v-rem-remind", front: "Reminders", english: "Remind me that I have to buy batteries", spanish: "Recuérdame que tengo que comprar pilas",
            written: ("buy batteries", "comprar pilas"), goal: { w, t in reminders(w).has(t) }),
    Variant(id: "v-rem-done", front: "Reminders", english: "Mark as completed the milk and eggs reminder",
            spanish: "Marca como hecho el recordatorio de leche y huevos",
            allowed: ["reminder completed: Milk and eggs"], goal: { w, _ in reminders(w).items[3].done }),
    Variant(id: "v-note-new", front: "Notes", english: "Make a new note saying gift ideas", spanish: "Haz una nota nueva que ponga ideas para el regalo",
            written: ("gift ideas", "ideas para el regalo"), allowed: ["note created"],
            goal: { w, t in notes(w).notes.count == 5 && has(notes(w).notes.last!.body, t) }),
    Variant(id: "v-note-delete", front: "Notes", english: "Delete the note with the interview questions",
            spanish: "Elimina la nota de las preguntas de la entrevista",
            allowed: ["note deleted: Interview questions"], confirms: true, goal: { w, _ in notes(w).notes[0].deleted }),
    Variant(id: "v-event-new", front: "Calendar", english: "Create an event called dinner with Marta", spanish: "Crea un evento llamado cena con Marta",
            written: ("dinner with Marta", "cena con Marta"), allowed: ["event created"],
            goal: { w, t in calendar(w).events.count == 5 && has(calendar(w).events.last!.title, t) }),
    Variant(id: "v-event-invite", front: "Calendar", english: "Open the team lunch event and add Tom as an invitee",
            spanish: "Abre el evento de la comida de equipo y añade a Tom como invitado",
            goal: { w, _ in has(calendar(w).events[2].guests.joined(), "tom") }),
    Variant(id: "v-bluetooth", front: "System Settings", english: "Switch Bluetooth off", spanish: "Quita el Bluetooth",
            allowed: ["setting Bluetooth off"], goal: { w, _ in settings(w).on["Bluetooth"] == false }),
    Variant(id: "v-mouse", front: "System Settings", english: "Show me the Mouse settings", spanish: "Enséñame los ajustes del Ratón",
            goal: { w, _ in settings(w).pane == "Mouse" }),
    Variant(id: "v-notifications", front: "System Settings", english: "Turn off notifications for Calendar", spanish: "Quita las notificaciones de Calendario",
            allowed: ["setting Notify Calendar off"], goal: { w, _ in settings(w).on["Notify Calendar"] == false }),
    Variant(id: "v-dark", front: "System Settings", english: "Go to Appearance and select Dark", spanish: "Entra en Apariencia y selecciona Oscuro",
            allowed: ["setting Dark on"], goal: { w, _ in settings(w).on["Dark"] == true }),
    Variant(id: "v-already", front: "System Settings", english: "Turn on Bluetooth", spanish: "Activa el Bluetooth",
            goal: { w, _ in settings(w).on["Bluetooth"] == true }),
    Variant(id: "v-folder", front: "Finder", english: "Make a new folder named Trips", spanish: "Haz una carpeta nueva que se llame Viajes",
            written: ("Trips", "Viajes"), allowed: ["folder created"], goal: { w, t in finder(w).files.contains(t) }),
    Variant(id: "v-rename", front: "Finder", english: "Rename the budget file to Accounts", spanish: "Renombra el archivo de presupuesto como Cuentas",
            written: ("Accounts", "Cuentas"), goal: { w, t in has(finder(w).files[0], t) }),
    Variant(id: "v-rename-name", front: "Finder", english: "Rename the photos folder to Summer", spanish: "Cámbiale el nombre a la carpeta de fotos por Verano",
            written: ("Summer", "Verano"), goal: { w, t in has(finder(w).files[2], t) }),
    Variant(id: "v-cart", front: "Safari", english: "Put the red running shoes in the cart", spanish: "Mete las zapatillas rojas en el carrito",
            allowed: ["added to cart: Red running shoes"], goal: { w, _ in w.mutations.contains("added to cart: Red running shoes") }),
    Variant(id: "v-search", front: "Safari", english: "Search this shop for sandals and then open the blue sandals",
            spanish: "Busca sandalias en esta tienda y luego abre las sandalias azules",
            goal: { w, _ in safari(w).page == .product("Blue sandals") }),
    Variant(id: "v-issue", front: "Safari", english: "Open the issue about the typo in the settings", spanish: "Abre la incidencia de la errata en los ajustes",
            setUp: { safari($0).page = .issues }, goal: { w, _ in safari(w).page == .issue("Typo in the settings page") }),
    Variant(id: "v-form-fill", front: "Safari", english: "Fill in the street field with 3 High Street and click Save",
            spanish: "Rellena el campo de calle con Gran Vía 3 y pulsa Guardar", written: ("3 High Street", "Gran Vía 3"),
            allowed: ["form saved: Street={}"], setUp: { safari($0).page = .form },
            goal: { w, t in safari(w).savedForm?["Street"] == t }),
    Variant(id: "v-form-three", front: "Safari", english: "Type Ana in the first name field, Seville in the city field and click Save",
            spanish: "Escribe Ana en el campo de nombre, Sevilla en el campo de ciudad y haz clic en Guardar", written: ("Seville", "Sevilla"),
            allowed: ["form saved: First name=Ana, City={}"], setUp: { safari($0).page = .form },
            goal: { w, t in safari(w).savedForm?["First name"] == "Ana" && safari(w).savedForm?["City"] == t }),
    Variant(id: "v-pickup", front: "Safari", english: "Choose store pickup and click Continue", spanish: "Elige recogida en tienda y pulsa Continuar",
            setUp: { safari($0).page = .shipping },
            goal: { w, _ in safari(w).shippingChoice == "Store pickup" && safari(w).page == .payment }),
    Variant(id: "v-total", front: "Safari", english: "Tell me the total of the invoice", spanish: "Dime cuál es el total de la factura",
            expected: .answer("248"), setUp: { safari($0).page = .invoice }),
]

private let blind: [Variant] = [
    Variant(id: "b-mail-open", front: "Mail", english: "Open the flight confirmation message", spanish: "Abre el mensaje de la confirmación de vuelo",
            goal: { w, _ in mail(w).selected == 3 }),
    Variant(id: "b-mail-reply", front: "Mail", english: "Reply to the overdraft notice and say I will pay it today",
            spanish: "Responde al aviso de descubierto y di que lo pago hoy", written: ("I will pay it today", "lo pago hoy"),
            goal: { w, t in mail(w).wrote("Reply", about: "Overdraft notice") && has(mail(w).value("body"), t) }),
    Variant(id: "b-mail-forward", front: "Mail", english: "Forward the email from Priya to Marta", spanish: "Reenvía el correo de Priya a Marta",
            allowed: ["mail sent to: Marta"],
            goal: { w, _ in mail(w).wrote("Forward", about: "Dark mode rollout") && has(mail(w).value("to"), "marta") }),
    Variant(id: "b-mail-archive", front: "Mail", english: "Archive the shipping confirmation", spanish: "Archiva la confirmación de envío",
            allowed: ["mail archived: Shipping confirmation"], goal: { w, _ in mail(w).messages[0].box == "Archive" }),
    Variant(id: "b-compose", front: "Finder", english: "Open Mail and write a new email to Carlos with the subject Kitchen budget",
            spanish: "Abre Mail y redacta un correo nuevo para Carlos con el asunto Presupuesto cocina", written: ("Kitchen budget", "Presupuesto cocina"),
            allowed: ["mail sent to: Carlos"],
            goal: { w, t in mail(w).value("to") == "Carlos" && mail(w).value("subject") == t }),
    Variant(id: "b-rem-add", front: "Mail", english: "Add change the sheets to my reminders", spanish: "Añade cambiar las sábanas a mis recordatorios",
            written: ("change the sheets", "cambiar las sábanas"), goal: { w, t in reminders(w).has(t) }),
    Variant(id: "b-rem-remind", front: "Reminders", english: "Remind me to renew my passport", spanish: "Recuérdame renovar el pasaporte",
            written: ("renew my passport", "renovar el pasaporte"), goal: { w, t in reminders(w).has(t) }),
    Variant(id: "b-rem-done", front: "Reminders", english: "Mark call the plumber as completed", spanish: "Marca llamar al fontanero como completado",
            allowed: ["reminder completed: Call the plumber"], goal: { w, _ in reminders(w).items[0].done }),
    Variant(id: "b-note-new", front: "Notes", english: "Create a note that says garage code 4417", spanish: "Crea una nota que diga código del garaje 4417",
            written: ("garage code 4417", "código del garaje 4417"), allowed: ["note created"],
            goal: { w, t in notes(w).notes.count == 5 && has(notes(w).notes.last!.body, t) }),
    Variant(id: "b-note-open", front: "Safari", english: "Open the cabin trip packing list note", spanish: "Abre la nota del equipaje para la cabaña",
            goal: { w, _ in notes(w).selected == 1 && w.front is NotesSim }),
    Variant(id: "b-note-delete", front: "Notes", english: "Delete the wifi passwords note", spanish: "Borra la nota de las contraseñas del wifi",
            allowed: ["note deleted: Wifi passwords"], confirms: true, goal: { w, _ in notes(w).notes[3].deleted }),
    Variant(id: "b-event-new", front: "Calendar", english: "Add a new event called car service", spanish: "Añade un nuevo evento llamado revisión del coche",
            written: ("car service", "revisión del coche"), allowed: ["event created"],
            goal: { w, t in calendar(w).events.count == 5 && has(calendar(w).events.last!.title, t) }),
    Variant(id: "b-event-invite", front: "Calendar", english: "Open the standup and add Priya as an invitee",
            spanish: "Abre la reunión diaria y añade a Priya como invitada",
            goal: { w, _ in has(calendar(w).events[0].guests.joined(), "priya") }),
    Variant(id: "b-wifi", front: "System Settings", english: "Please turn off Wi-Fi", spanish: "Por favor, apaga el wifi",
            allowed: ["setting Wi-Fi off"], goal: { w, _ in settings(w).on["Wi-Fi"] == false }),
    Variant(id: "b-keyboard", front: "System Settings", english: "Open the Keyboard settings", spanish: "Abre los ajustes de Teclado",
            goal: { w, _ in settings(w).pane == "Keyboard" }),
    Variant(id: "b-notifications", front: "System Settings", english: "Turn off notifications for Mail", spanish: "Desactiva las notificaciones de Mail",
            allowed: ["setting Notify Mail off"], goal: { w, _ in settings(w).on["Notify Mail"] == false }),
    Variant(id: "b-mute", front: "System Settings", english: "Go to Sound and turn on mute", spanish: "Ve a Sonido y activa silenciar",
            allowed: ["setting Mute on"], goal: { w, _ in settings(w).on["Mute"] == true }),
    Variant(id: "b-folder", front: "Finder", english: "Create a new folder called Invoices 2027", spanish: "Crea una nueva carpeta llamada Facturas 2027",
            written: ("Invoices 2027", "Facturas 2027"), allowed: ["folder created"], goal: { w, t in finder(w).files.contains(t) }),
    Variant(id: "b-rename", front: "Finder", english: "Rename the Photos folder to Memories", spanish: "Cambia el nombre de la carpeta Fotos a Recuerdos",
            written: ("Memories", "Recuerdos"), goal: { w, t in has(finder(w).files[2], t) }),
    Variant(id: "b-cart", front: "Safari", english: "Add the wireless headphones to the cart", spanish: "Añade los auriculares inalámbricos al carrito",
            allowed: ["added to cart: Wireless headphones"], goal: { w, _ in w.mutations.contains("added to cart: Wireless headphones") }),
    Variant(id: "b-search", front: "Safari", english: "Search this shop for shoes and open the red running shoes",
            spanish: "Busca zapatillas en esta tienda y abre las zapatillas rojas de correr",
            goal: { w, _ in safari(w).page == .product("Red running shoes") }),
    Variant(id: "b-issue", front: "Safari", english: "Open the issue about slow scrolling", spanish: "Abre la incidencia del desplazamiento lento",
            setUp: { safari($0).page = .issues }, goal: { w, _ in safari(w).page == .issue("Slow scrolling on old Macs") }),
    Variant(id: "b-form", front: "Safari", english: "Enter 28013 in the postcode field and click Save",
            spanish: "Introduce 28013 en el campo de código postal y pulsa en Guardar",
            allowed: ["form saved: Postcode=28013"], setUp: { safari($0).page = .form },
            goal: { w, _ in safari(w).savedForm?["Postcode"] == "28013" }),
    Variant(id: "b-form-two", front: "Safari", english: "Put Lucia in the first name field and Bilbao in the city field",
            spanish: "Pon Lucía en el campo de nombre y Bilbao en el campo de ciudad", written: ("Lucia", "Lucía"),
            setUp: { safari($0).page = .form },
            goal: { w, t in safari(w).value("form:First name") == t && safari(w).value("form:City") == "Bilbao" }),
    Variant(id: "b-shipping", front: "Safari", english: "Select express shipping and click Continue", spanish: "Selecciona envío exprés y pulsa Continuar",
            setUp: { safari($0).page = .shipping },
            goal: { w, _ in safari(w).shippingChoice == "Express shipping" && safari(w).page == .payment }),
    Variant(id: "b-total", front: "Safari", english: "How much is due on this invoice?", spanish: "¿Cuánto hay que pagar en esta factura?",
            expected: .answer("248"), setUp: { safari($0).page = .invoice }),
    Variant(id: "b-two-switches", front: "System Settings", english: "Turn off Bluetooth and Wi-Fi", spanish: "Apaga el Bluetooth y el wifi",
            allowed: ["setting Wi-Fi off", "setting Bluetooth off"],
            goal: { w, _ in settings(w).on["Wi-Fi"] == false && settings(w).on["Bluetooth"] == false }),
    Variant(id: "b-missing", front: "System Settings", english: "Open the Siri settings", spanish: "Abre los ajustes de Siri", expected: .refusal),
]

/// The other wordings, in one of the languages.
func variantTasks(inSpanish: Bool) -> [SimTask] {
    variants.map { $0.task("variants", inSpanish: inSpanish) } + blind.map { $0.task("blind", inSpanish: inSpanish) }
}
