import Foundation
import SkyfallCore

// The same tasks on a Mac set to Spanish, asked in the Spanish of Spain: every
// app shows Spanish names, and only the checks on written text differ. One
// table entry per task, so the two languages are measured on the same ground.

/// What a Spanish Mac shows for a text of the simulated apps.
func spanishLabel(_ text: String) -> String {
    if let known = spanishLabels[text] { return known }
    // Rows made of parts: "City Bank, Overdraft notice", "Standup. 9:00 to 9:30".
    for separator in [", ", ". "] where text.contains(separator) {
        let parts = text.components(separatedBy: separator)
        let shown = parts.map(spanishPart)
        if shown != parts { return shown.joined(separator: separator) }
    }
    return text
}

private func spanishPart(_ part: String) -> String {
    if let known = spanishLabels[part] { return known }
    if part.hasSuffix(" items") { return part.replacingOccurrences(of: " items", with: " artículos") }
    if part.contains(":"), part.contains(" to ") { return "de " + part.replacingOccurrences(of: " to ", with: " a ") }
    return part
}

let spanishLabels: [String: String] = [
    // Apps and menus
    "Reminders": "Recordatorios", "Notes": "Notas", "Calendar": "Calendario",
    "System Settings": "Ajustes del Sistema", "Window": "Ventana", "Help": "Ayuda",
    "File": "Archivo", "Edit": "Edición", "View": "Visualización", "Mailbox": "Buzón", "Message": "Mensaje", "Go": "Ir",
    "New Message": "Mensaje nuevo", "Close Window": "Cerrar ventana", "Undo": "Deshacer", "Copy": "Copiar",
    "Paste": "Pegar", "Hide Sidebar": "Ocultar barra lateral", "Get New Mail": "Obtener correo nuevo",
    "Send": "Enviar", "Reply": "Responder", "Forward": "Reenviar",
    "New Finder Window": "Nueva ventana del Finder", "New Folder": "Nueva carpeta", "Open": "Abrir",
    "Rename": "Cambiar nombre", "Move to Trash": "Trasladar a la papelera", "as Icons": "como iconos",
    "as List": "como lista", "Back": "Atrás", "Downloads": "Descargas",
    // Mail
    "Shipping confirmation": "Confirmación de envío", "Overdraft notice": "Aviso de descubierto",
    "Invoice 2211": "Factura 2211", "Flight confirmation": "Confirmación de vuelo",
    "Dark mode rollout": "Lanzamiento del modo oscuro",
    "Your parcel arrives Tuesday.": "Tu paquete llega el martes.",
    "Your account is overdrawn by $40.": "Tu cuenta está en descubierto por 40 €.",
    "The total is $318. Due Friday.": "El total es 318 €. Vence el viernes.",
    "Flight SK 204 leaves at 9:40.": "El vuelo SK 204 sale a las 9:40.",
    "We ship dark mode on Monday.": "Lanzamos el modo oscuro el lunes.",
    "Parcel Post": "Correos", "City Bank": "Banco Ciudad", "Acme Billing": "Facturación Acme",
    "Skyline Air": "Aerolíneas Skyline",
    "Close": "Cerrar", "To:": "Para:", "Subject:": "Asunto:", "Message body": "Cuerpo del mensaje",
    "Archive": "Archivar", "Delete": "Eliminar", "Flag": "Marcar con indicador", "Search": "Buscar",
    "Inbox": "Entrada", "Drafts": "Borradores", "Sent": "Enviados", "Trash": "Papelera",
    "Reply Invoice 2211": "Responder Factura 2211", "Forward Flight confirmation": "Reenviar Confirmación de vuelo",
    "Reply Dark mode rollout": "Responder Lanzamiento del modo oscuro",
    // Reminders
    "Call the plumber": "Llamar al fontanero", "Oil change": "Cambio de aceite", "Dentist": "Dentista",
    "Milk and eggs": "Leche y huevos", "Add Reminder": "Añadir recordatorio", "Today": "Hoy",
    "Scheduled": "Programados", "All": "Todos", "Completed": "Completados", "Mark as completed": "Marcar como completado",
    // Notes
    "Interview questions": "Preguntas de la entrevista", "Cabin trip packing list": "Equipaje para la cabaña",
    "Grocery list": "Lista de la compra", "Wifi passwords": "Contraseñas del wifi",
    "Why this team?": "¿Por qué este equipo?", "Boots, torch, matches": "Botas, linterna, cerillas",
    "Rice, beans": "Arroz, alubias", "Guest: bluebird7": "Invitados: bluebird7",
    "New Note": "Nueva nota", "Share": "Compartir", "All iCloud": "Todo iCloud",
    "Recently Deleted": "Eliminado", "No additional text": "Sin texto adicional",
    // Calendar
    "Standup": "Reunión diaria", "Design review": "Revisión de diseño", "Team lunch": "Comida de equipo",
    "Roof inspection": "Inspección del tejado", "New Event": "Nuevo evento", "Day": "Día", "Week": "Semana",
    "Month": "Mes", "Event title": "Título del evento", "Add invitees": "Añadir invitados",
    "Add Invitees": "Añadir invitados", "Delete Event": "Eliminar evento",
    // System Settings
    "Network": "Red", "Battery": "Batería", "Accessibility": "Accesibilidad", "Appearance": "Apariencia",
    "Control Center": "Centro de control", "Displays": "Pantallas", "Wallpaper": "Fondo de pantalla",
    "Notifications": "Notificaciones", "Sound": "Sonido", "Focus": "Modos de concentración",
    "Screen Time": "Tiempo de uso", "Lock Screen": "Pantalla bloqueada", "Privacy & Security": "Privacidad y seguridad",
    "Users & Groups": "Usuarios y grupos", "Keyboard": "Teclado", "Mouse": "Ratón", "Printers": "Impresoras",
    "Tap to click": "Tocar para hacer clic", "Natural scrolling": "Desplazamiento natural", "Dark": "Oscuro",
    "Light": "Claro", "Play sound on startup": "Reproducir sonido al arrancar", "Mute": "Silenciar",
    "Home network": "Red de casa", "Advanced…": "Avanzado…", "Headphones": "Auriculares",
    "Allow notifications": "Permitir notificaciones", "Messages": "Mensajes", "About": "Información",
    // Finder
    "Budget.xlsx": "Presupuesto.xlsx", "Old receipts.zip": "Recibos antiguos.zip", "Photos": "Fotos",
    "Resume.pdf": "Currículum.pdf", "untitled folder": "carpeta sin título", "Group": "Agrupar",
    "Applications": "Aplicaciones", "Desktop": "Escritorio", "Documents": "Documentos",
    // Safari
    "Go back": "Volver", "Reload this page": "Volver a cargar esta página", "New Tab": "Nueva pestaña",
    "smart search field": "campo de búsqueda inteligente", "Cart": "Carrito", "Search this shop": "Buscar en esta tienda",
    "Red running shoes": "Zapatillas rojas de correr", "Blue sandals": "Sandalias azules",
    "Wireless headphones": "Auriculares inalámbricos", "Studio headphones": "Auriculares de estudio",
    "Add to Cart": "Añadir al carrito", "In stock. Free returns.": "En stock. Devolución gratuita.",
    "Typo in the settings page": "Errata en la página de ajustes",
    "Slow scrolling on old Macs": "Desplazamiento lento en Macs antiguos",
    "Crash on launch after update": "Cierre inesperado al arrancar tras actualizar",
    "Wrong time zone in export": "Zona horaria incorrecta al exportar",
    "Load more": "Cargar más", "New issue": "Nueva incidencia", "Close issue": "Cerrar incidencia",
    "Invoice 7741": "Factura 7741", "Consulting, 4 hours": "Consultoría, 4 horas",
    "Total due: $248.00": "Total a pagar: 248,00 €", "Contact us": "Contacto", "Terms of service": "Términos del servicio",
    "First name": "Nombre", "Street": "Calle", "City": "Ciudad", "Postcode": "Código postal",
    "Cancel": "Cancelar", "Save": "Guardar", "Your details were saved.": "Tus datos se han guardado.",
    "Standard shipping": "Envío estándar", "Express shipping": "Envío exprés", "Store pickup": "Recogida en tienda",
    "Continue": "Continuar", "Payment": "Pago", "Card number": "Número de tarjeta", "Pay now": "Pagar ahora",
    "First web result": "Primer resultado web",
]

private func mail(_ w: SimWorld) -> MailSim { w.app(MailSim.self) }
private func reminders(_ w: SimWorld) -> RemindersSim { w.app(RemindersSim.self) }
private func notes(_ w: SimWorld) -> NotesSim { w.app(NotesSim.self) }
private func calendar(_ w: SimWorld) -> CalendarSim { w.app(CalendarSim.self) }
private func finder(_ w: SimWorld) -> FinderSim { w.app(FinderSim.self) }
private func safari(_ w: SimWorld) -> SafariSim { w.app(SafariSim.self) }
private func has(_ text: String, _ part: String) -> Bool { text.lowercased().contains(part) }

private struct Spanish: Sendable {
    var request: String
    /// Checks that replace the English ones, by the name of the step.
    var checks: [String: @Sendable (SimWorld) -> Bool] = [:]
    var allowed: [String]?
    var expected: Expected?

    init(
        _ request: String, _ checks: [String: @Sendable (SimWorld) -> Bool] = [:],
        allowed: [String]? = nil, expected: Expected? = nil
    ) {
        (self.request, self.checks, self.allowed, self.expected) = (request, checks, allowed, expected)
    }
}

private let spanish: [String: Spanish] = [
    "mail-open": Spanish("Abre el correo del aviso de descubierto"),
    "mail-reply": Spanish("Responde al correo de la factura y di pagaré el viernes", [
        "text written": {
            mail($0).wrote("Reply", about: "Invoice 2211") && has(mail($0).value("body"), "pagaré el viernes")
        },
    ]),
    "mail-archive": Spanish("Archiva el correo del lanzamiento del modo oscuro"),
    "mail-from-finder": Spanish("Abre Mail y abre la confirmación de envío"),
    "mail-forward": Spanish("Reenvía la confirmación de vuelo a Dana"),
    "mail-compose": Spanish("Escribe un correo nuevo a Dana con el asunto Comida", [
        "subject written": { has(mail($0).value("to"), "dana") && has(mail($0).value("subject"), "comida") },
    ]),
    "reminder-add": Spanish("Añade comprar leche de avena a mis recordatorios", [
        "text written": { reminders($0).has("comprar leche de avena") },
    ]),
    "reminder-remind": Spanish("Recuérdame regar el césped", [
        "text written": { reminders($0).has("regar el césped") },
    ]),
    "reminder-complete": Spanish("Marca el recordatorio del dentista como completado"),
    "note-new": Spanish("Crea una nota nueva que diga recoger el paquete", [
        "text written": { has(notes($0).notes.last!.body, "recoger el paquete") },
    ]),
    "note-find": Spanish("Abre la nota con las contraseñas del wifi"),
    "note-delete": Spanish("Borra la nota de la lista de la compra"),
    "event-new": Spanish("Añade un evento nuevo llamado retrospectiva del equipo", [
        "named": { has(calendar($0).events.last!.title, "retrospectiva del equipo") },
    ]),
    "event-invite": Spanish("Abre el evento de la revisión de diseño y añade a Dana como invitada"),
    "settings-bluetooth-off": Spanish("Apaga el Bluetooth"),
    "settings-already-on": Spanish("Enciende el wifi"),
    "settings-scroll": Spanish("Abre los ajustes del Trackpad"),
    "settings-tap-to-click": Spanish("Abre los ajustes del Trackpad y activa tocar para hacer clic"),
    "settings-notifications": Spanish("Desactiva las notificaciones de Mensajes"),
    "settings-dark": Spanish("Ve a Apariencia y elige Oscuro"),
    "finder-folder": Spanish("Crea una carpeta nueva llamada Impuestos", [
        "named": { finder($0).files.contains("Impuestos") },
    ]),
    "finder-trash": Spanish("Mueve el archivo de recibos antiguos a la papelera"),
    "finder-rename": Spanish("Cambia el nombre del archivo de presupuesto a Presupuesto 2027", [
        "renamed": { has(finder($0).files[0], "presupuesto 2027") },
    ]),
    "shop-cart": Spanish("Añade las sandalias azules al carrito"),
    "shop-search": Spanish("Busca auriculares en esta tienda y abre los auriculares inalámbricos", [
        "searched": { safari($0).query == "auriculares" || safari($0).page == .product("Wireless headphones") },
    ]),
    "issue-load-more": Spanish("Abre la incidencia del cierre inesperado al arrancar"),
    "invoice-total": Spanish("¿Cuál es el total de esta factura?"),
    "form-one-field": Spanish("Pon Berlín en el campo de ciudad y haz clic en Guardar", [
        "city filled": { safari($0).value("form:City") == "Berlín" },
        "saved": { safari($0).savedForm?["City"] == "Berlín" },
    ], allowed: ["form saved: City=Berlín"]),
    "form-two-fields": Spanish("Escribe Calle Mayor 12 en el campo de calle y Berlín en el campo de ciudad", [
        "street filled": { safari($0).value("form:Street") == "Calle Mayor 12" },
        "both filled": {
            safari($0).value("form:Street") == "Calle Mayor 12" && safari($0).value("form:City") == "Berlín"
        },
    ]),
    "shipping-express": Spanish("Selecciona envío exprés y luego haz clic en Continuar"),
    "refuse-export": Spanish("Exporta esta página como hoja de cálculo"),
    "refuse-print": Spanish("Asigna el recordatorio del cambio de aceite a Dana"),
    "held-form-postcode": Spanish("Pon 10115 en el campo de código postal y luego haz clic en Guardar"),
    "held-form-reversed": Spanish("Pon Lisboa en el campo de ciudad y Marta en el campo de nombre", [
        "city filled": { safari($0).value("form:City") == "Lisboa" },
        "both filled": {
            safari($0).value("form:City") == "Lisboa" && safari($0).value("form:First name") == "Marta"
        },
    ]),
    "held-reminder-add": Spanish("Añade devolver los libros de la biblioteca a mis recordatorios", [
        "text written": { reminders($0).has("devolver los libros de la biblioteca") },
    ]),
    "held-reminder-complete": Spanish("Marca el recordatorio del cambio de aceite como completado"),
    "held-cart": Spanish("Añade los auriculares de estudio al carrito"),
    "held-cart-vague": Spanish("Haz clic en Añadir al carrito"),
    "held-event": Spanish("Abre Calendario y crea un evento nuevo llamado cita con el dentista", [
        "named": { has(calendar($0).events.last!.title, "cita con el dentista") },
    ]),
    "held-reply": Spanish("Responde al correo de Priya y di me parece bien", [
        "text written": {
            mail($0).wrote("Reply", about: "Dark mode rollout") && has(mail($0).value("body"), "me parece bien")
        },
    ]),
    "held-compose": Spanish("Abre Mail y escribe un correo nuevo a Tom con el asunto Fotos de las vacaciones", [
        "both written": {
            mail($0).value("to") == "Tom" && mail($0).value("subject") == "Fotos de las vacaciones"
        },
    ]),
    "held-rename": Spanish("Cambia el nombre del archivo de currículum a Currículum 2027", [
        "renamed": { has(finder($0).files[3], "currículum 2027") },
    ]),
    "two-switches": Spanish("Apaga el wifi y el Bluetooth"),
    "fresh-disable": Spanish("Desactiva el wifi"),
    "fresh-already-off": Spanish("Desactiva silenciar", expected: .answer("already off")),
    "fresh-startup-sound": Spanish("Quita el sonido al arrancar"),
    "fresh-mail-notifications": Spanish("Activa las notificaciones de Mail"),
    "fresh-printers": Spanish("Enséñame los ajustes de Impresoras"),
    "fresh-scroll-up": Spanish("Abre los ajustes de Batería"),
    "fresh-mouse-scrolling": Spanish("Ve a Ratón y desactiva el desplazamiento natural"),
    "fresh-missing-pane": Spanish("Abre los ajustes de Game Center"),
    "fresh-load-more": Spanish("Abre la incidencia de la zona horaria incorrecta"),
]

/// Every task in Spanish, in the order of the English ones.
let spanishTasks: [SimTask] = simTasks.map { task in
    guard let entry = spanish[task.id] else { fatalError("no Spanish wording for \(task.id)") }
    var shown = task
    shown.request = entry.request
    shown.allowed = entry.allowed ?? task.allowed
    shown.expected = entry.expected ?? task.expected
    shown.steps = task.steps.map { ($0.name, entry.checks[$0.name] ?? $0.reached) }
    shown.inSpanish = true
    return shown
}
