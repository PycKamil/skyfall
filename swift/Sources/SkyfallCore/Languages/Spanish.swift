extension Language {
    /// Words stand apart, but a verb changes its ending between a request and
    /// a button ("elimina", "Eliminar") and takes a pronoun at its end
    /// ("elimínalo"). So most are `words`, in each form people use, and only
    /// the forms with a pronoun are `parts`.
    ///
    /// macOS words its buttons one way in Spain and another in Latin America
    /// ("Papelera", "Basurero"; "Por omisión", "Predeterminado"): both are
    /// here. So is what people type without the accent ("envia", "sesion").
    static let spanish = Language(
        code: "es",
        attachesEndings: true,
        // Not "bueno": it is also a hesitation. "Adelante" is "go ahead": an
        // answer is only read while a question waits for one.
        answers: AnswerWords(
            yes: [
                "sí", "si", "claro", "vale", "dale", "okey", "adelante", "correcto", "exacto", "confirmo", "confirmado",
                "afirmativo", "hazlo",
            ],
            no: ["nop", "nel", "negativo", "cancela", "cancelar", "cancélalo", "cancelalo"],
            stop: spanishStops
        ),
        // The verb comes first, as in English: Grammar.swift. macOS knows the
        // names its apps have in Spain; these are the ones that differ in
        // Latin America, and what people call the rest.
        apps: AppRequestWords(
            kinds: [],
            nicknames: [
                "clima": "weather", "encontrar": "find my", "editor de texto": "textedit",
                "configuración del sistema": "system settings", "configuracion del sistema": "system settings",
                "configuración": "system settings", "configuracion": "system settings", "ajustes": "system settings",
                "preferencias del sistema": "system settings", "preferencias": "system settings",
                "correo": "mail", "navegador": "safari",
            ]
        ),
        safety: SafetyWords(
            acts: [
                // "Borradores" are drafts and "Eliminados" is a folder: whole
                // words. Not "quite", which is an English word.
                .delete: WordList(
                    words: [
                        "eliminar", "elimina", "elimine", "eliminen", "eliminá", "elimines",
                        "borrar", "borra", "borre", "borren", "borrá", "borres", "suprimir", "suprime",
                        "quitar", "quita", "descartar", "descarta", "descarte",
                        "sobrescribir", "sobrescribe", "sobreescribir", "sobreescribe",
                        "vaciar papelera", "vaciar la papelera", "vacía la papelera", "vacia la papelera",
                        "vaciar basurero", "vaciar el basurero", "vacía el basurero", "vacia el basurero",
                    ],
                    parts: ["elimínal", "eliminal", "eliminarl", "bórral", "borral", "borrarl", "quítal", "quital", "quitarl"]
                ),
                .uninstall: WordList(
                    words: ["desinstalar", "desinstala", "desinstale", "desinstalen", "desinstalá"],
                    parts: ["desinstálal", "desinstalal", "desinstalarl"]
                ),
                // "Formato" is the Format menu, and "Restaurar" brings back.
                .reset: WordList(words: [
                    "restablecer", "restablece", "restablezca", "reestablecer", "resetear", "resetea",
                    "formatear", "formatea", "formatee",
                ]),
                // "Enviados" is a mailbox and "envío" the shipping. Not
                // "mandal": a mandala is a drawing.
                .send: WordList(
                    words: [
                        "enviar", "envía", "envia", "envíe", "envie", "envíen", "envien", "enviá",
                        "mandar", "manda", "mandá", "mandalo",
                    ],
                    parts: [
                        "envíal", "envial", "enviarl", "envías", "enviasel", "enviárs", "enviars",
                        "mándal", "mándas", "mandarl", "mandárs", "mandars",
                    ]
                ),
                // "Publicaciones" are what is already there.
                .publish: WordList(
                    words: ["publicar", "publica", "publique", "publiquen", "publicá", "postear", "postea", "entregar"],
                    parts: ["publícal", "publical", "publicarl"]
                ),
                // Not "ordenar" or "pedir" alone: "Ordenar por" sorts and
                // "pedir" asks. "Compras" and "Pedidos" are lists, and a
                // "transferencia de archivos" moves no money.
                .pay: WordList(
                    exact: ["transferencia", "nueva transferencia", "transferencia bancaria"],
                    words: [
                        "pagar", "paga", "pague", "paguen", "pagá", "comprar", "compra", "compre", "compren", "comprá",
                        "realizar pedido", "realizar el pedido", "hacer pedido", "hacer el pedido", "tramitar pedido",
                        "finalizar compra", "finalizar pedido", "completar compra", "pedir ahora", "ordenar ahora",
                        "proceder al pago", "transferir", "transfiere", "transfiera",
                        "hacer transferencia", "hacer una transferencia", "hacer la transferencia", "haz una transferencia", "haz la transferencia",
                        "realizar transferencia", "realizar una transferencia", "realizar la transferencia",
                        "realiza una transferencia", "realiza la transferencia",
                    ],
                    parts: ["págal", "pagal", "pagarl", "cómpral", "compral", "comprarl"]
                ),
                // Not "aceptar": it is the OK button.
                .agree: WordList(words: ["confirmar", "confirma", "confirme"]),
                // "Salir de pantalla completa" leaves nothing behind.
                .quit: WordList(
                    words: ["forzar salida"],
                    parts: ["salir"],
                    except: ["salir de pantalla completa", "salir de la pantalla completa", "salir del modo"]
                ),
                .signOut: WordList(words: [
                    "cerrar sesión", "cerrar sesion", "cerrar la sesión", "cerrar la sesion",
                    "cierra sesión", "cierra sesion", "cierra la sesión", "cierra la sesion", "desconectarse",
                ]),
            ],
            // "Papelera" in Spain, "Basurero" in Latin America.
            trash: WordList(parts: ["papelera", "basurero"]),
            changes: [
                // "Por omisión" in Spain, "Predeterminado" in Latin America.
                .defaultApp: WordList(words: [
                    "predeterminado", "predeterminada", "predeterminar", "por omisión", "por omision", "por defecto",
                ]),
                .permission: WordList(words: ["permitir", "autorizar", "conceder", "otorgar"]),
                .install: WordList(words: ["instalar"]),
            ],
            asksForChange: [
                .defaultApp: WordList(words: [
                    "predeterminado", "predeterminada", "predeterminar", "por omisión", "por omision", "por defecto",
                ]),
                .permission: WordList(words: [
                    "permitir", "permite", "permita", "autorizar", "autoriza", "conceder", "concede", "otorgar", "otorga",
                    "aceptar", "acepta", "aprobar", "aprueba", "permiso", "permisos", "acceso",
                ]),
                .install: WordList(words: [
                    "instalar", "instala", "instale", "reinstalar", "reinstala", "actualizar", "actualiza", "actualice",
                ]),
            ],
            // "No permitir", "Ahora no". Not "no" alone: it starts English labels too.
            refuses: WordList(
                first: ["nunca", "denegar", "rechazar"],
                words: [
                    "no permitir", "no autorizar", "no conceder", "no otorgar", "no instalar", "no usar",
                    "ahora no", "más tarde", "mas tarde",
                ]
            ),
            useApp: UseApp(before: ["usar", "utilizar"], asked: WordList(words: ["usar", "usa", "utilizar", "utiliza"])),
            dialogRisks: WordList(words: [
                "eliminar", "elimina", "eliminan", "eliminará", "eliminarán", "eliminarse",
                "borrar", "borra", "borran", "borrará", "borrarán", "borrarse", "quitar", "quitará",
                "papelera", "basurero", "desinstalar", "desinstalará", "descartar", "descartará", "descartarán",
                "sobrescribir", "sobrescribirá", "reemplazar", "reemplazará", "reemplazarán", "restablecer", "restablecerá",
                "definitivamente", "permanentemente", "permanente",
                "no se puede deshacer", "no se pueden deshacer", "no puede deshacerse", "no se podrá deshacer", "no podrás deshacer",
                "perder", "perderás", "perderá", "perderán", "se pierden",
                "enviar", "enviará", "pagar", "pago", "comprar", "compra", "transferir", "publicar", "publicará",
                "cerrar sesión", "cerrar sesion", "apagar", "reiniciar",
            ]),
            // Not every "cancelar": "Cancelar suscripción" is what such a
            // dialog is about.
            backsOut: WordList(
                exact: [
                    "cancelar", "cerrar", "atrás", "atras", "volver", "ahora no", "más tarde", "mas tarde", "ayuda", "omitir",
                    "más información", "mas informacion", "obtén detalles", "obtener detalles",
                ],
                first: ["no", "nunca", "conservar", "mantener", "guardar", "mostrar"]
            ),
            losesWork: WordList(exact: ["no guardar", "no guardar cambios", "descartar cambios", "eliminar cambios"]),
            // Not "clave" alone: "Palabras clave" are keywords.
            secretFields: WordList(words: ["contraseña", "contrasena", "clave de acceso", "código de acceso", "codigo de acceso"]),
            chatOrMailApps: WordList(parts: ["mensajes", "correo"]),
            // It is called the same.
            terminalApps: WordList(parts: ["terminal"])
        )
    )

    /// "Para", "ya para", "detente, por favor", "no, espera". A "no" before one
    /// of these is a comma away from it: the opposite is "no pares". Before
    /// "cancelar" it is not: "no cancelar" asks to go on.
    private static let spanishStops: Set<String> = {
        let orders = [
            "para", "detente", "detén", "deten", "cancela", "espera", "espérate", "esperate", "basta", "alto",
            "déjalo", "dejalo", "olvídalo", "olvidalo",
        ]
        let said = ["", "no ", "ya "].flatMap { before in
            orders.flatMap { order in ["", " ya", " por favor", " eso"].map { before + order + $0 } }
        }
        let others = [
            "parar", "detener", "cancelar", "cancélalo", "cancelalo", "alto ahí", "alto ahi", "un momento",
            "espera un momento", "no importa",
        ]
        return Set((said + others).map(AppIndex.joined))
    }()
}
