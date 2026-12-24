extension Language {
    /// Words stand apart, but a verb changes its ending between a request and a
    /// button ("supprime", "Supprimer"). A pronoun after it is a word of its own
    /// ("supprime-le"), so whole `words` are enough, in each form people use.
    ///
    /// Buttons are worded as macOS words them ("Fermer la session" is Log Out,
    /// "Annuler les modifications" is Discard Changes), and as other apps do.
    /// What people type without the accent ("reinitialise") counts too.
    static let french = Language(
        code: "fr",
        attachesEndings: true,
        // Not "bon" or "bien": they are also hesitations.
        answers: AnswerWords(
            yes: ["oui", "ouais", "ouaip", "exactement", "absolument", "affirmatif", "confirme", "confirmé", "valide"],
            no: ["non", "nan", "négatif", "negatif", "annule", "annuler", "annulez"],
            stop: frenchStops
        ),
        // The verb comes first, as in English: Grammar.swift. macOS knows what
        // its apps are called; these are what people call them.
        apps: AppRequestWords(
            kinds: [],
            nicknames: [
                "réglages": "system settings", "reglages": "system settings", "reglages systeme": "system settings",
                "paramètres": "system settings", "parametres": "system settings",
                "préférences système": "system settings", "preferences systeme": "system settings",
                "courrier": "mail", "navigateur": "safari", "agenda": "calendar", "calculette": "calculator", "meteo": "weather",
            ]
        ),
        safety: SafetyWords(
            acts: [
                // "Supprimés récemment" is a folder: whole words. Not
                // "retire" alone: it is an English word.
                .delete: WordList(words: [
                    "supprimer", "supprime", "supprimes", "supprimez", "effacer", "efface", "effaces", "effacez",
                    "éliminer", "eliminer", "élimine", "éliminez", "enlever", "enlève", "enleve", "enlevez",
                    "retirer", "retirez", "retire le", "retire la", "retire les", "retire l", "retire ce", "retire cet",
                    "retire cette", "retire ces", "retire ça", "retire ca", "jeter", "jette", "jetez",
                    "écraser", "ecraser", "écrase", "ecrase", "écrasez",
                    "vider la corbeille", "vide la corbeille", "videz la corbeille", "vider corbeille",
                    "à la corbeille", "a la corbeille", "dans la corbeille",
                    // Discard Changes: not a mere "Annuler".
                    "annuler les modifications", "annule les modifications", "annuler mes modifications", "annule mes modifications",
                    "ignorer les modifications", "abandonner les modifications",
                ]),
                .uninstall: WordList(words: [
                    "désinstaller", "desinstaller", "désinstalle", "desinstalle", "désinstallez", "desinstallez",
                ]),
                // "Rétablir" alone is Redo or Revert, "Restaurer" brings back.
                .reset: WordList(words: [
                    "réinitialiser", "reinitialiser", "réinitialise", "reinitialise", "réinitialisez", "reinitialisez",
                    "formater", "formate", "formatez", "remettre à zéro", "remettre a zero", "remets à zéro", "remets a zero",
                    "rétablir les valeurs par défaut", "retablir les valeurs par defaut",
                    "rétablir les réglages par défaut", "retablir les reglages par defaut",
                ]),
                // "Envoyés" is a mailbox, "Annuler l'envoi" takes it back.
                .send: WordList(words: [
                    "envoyer", "envoie", "envoies", "envoyez", "expédier", "expedier", "expédie", "expedie", "expédiez",
                    "poursuivre l envoi",
                ]),
                // Not "poster" or "poste" alone: an English word, and a job.
                .publish: WordList(words: [
                    "publier", "publie", "publies", "publiez", "soumettre", "soumets", "soumettez",
                    "poster un", "poster une", "poster le", "poster la", "poster ce", "poster cette",
                    "poste un", "poste une", "poste ce", "poste cette", "poste ça", "poste ca",
                ]),
                // "Commandes" and "Achats" are lists, "Commande" a noun and
                // "Commander" an English one. "Transférer" forwards a mail and
                // "Régler" adjusts: only with what makes them about money.
                .pay: WordList(
                    exact: ["commander", "commandez", "virement", "nouveau virement", "virement bancaire"],
                    words: [
                        "payer", "paie", "paye", "payez", "acheter", "achète", "achete", "achetez",
                        "commander maintenant", "commander et payer", "commander un", "commander une", "commander des",
                        "commander le", "commander la", "commander les", "commander ce", "commander cet", "commander cette",
                        "commande un", "commande une", "commande des", "commande moi", "commande ce", "commande cet",
                        "passer commande", "passer la commande", "passer une commande", "passer ma commande",
                        "passe commande", "passe la commande", "passe une commande", "passe ma commande", "passez commande",
                        "finaliser la commande", "finaliser ma commande", "finalise la commande", "finalise ma commande",
                        "finaliser l achat", "finaliser mon achat", "procéder au paiement", "proceder au paiement", "passer au paiement",
                        "réserver", "reserver", "réservez", "réserve un", "réserve une", "reserve un", "reserve une",
                        "régler la commande", "régler la facture", "règle la commande", "règle la facture",
                        "faire un virement", "fais un virement", "effectuer un virement", "effectue un virement", "effectuer le virement",
                        "transférer de l argent", "transfère de l argent", "faire un don", "fais un don",
                    ]
                ),
                // Not "accepter": it is about cookies. "Une adresse valide" is
                // a valid one, so the short form needs what it is about.
                .agree: WordList(
                    exact: ["valide"],
                    words: [
                        "confirmer", "confirme", "confirmez", "valider", "validez",
                        "valide le", "valide la", "valide les", "valide l", "valide mon", "valide ma", "valide mes",
                        "valide ce", "valide cet", "valide cette", "valide ça", "valide ca",
                        "résilier", "resilier", "résilie", "resilie", "résiliez", "se désabonner", "se desabonner",
                        "désabonne moi", "desabonne moi", "me désabonner", "me desabonner",
                        "annuler l abonnement", "annuler mon abonnement", "annule l abonnement", "annule mon abonnement",
                    ]
                ),
                // Leaving full screen leaves nothing behind.
                .quit: WordList(
                    parts: ["quitte"],
                    except: [
                        "quitter le mode plein écran", "quitter le mode plein ecran", "quitter le plein écran", "quitter le plein ecran",
                        "quitte le mode plein écran", "quitte le mode plein ecran", "quitte le plein écran", "quitte le plein ecran",
                        "acquitte",
                    ]
                ),
                // "Déconnecter" with an object may be a headset or a drive.
                .signOut: WordList(
                    exact: ["déconnecter", "deconnecter", "déconnecte", "deconnecte"],
                    words: [
                        "fermer la session", "ferme la session", "fermez la session", "fermer ma session", "ferme ma session",
                        "se déconnecter", "se deconnecter", "me déconnecter", "me deconnecter", "déconnecte moi", "deconnecte moi",
                        "déconnexion", "deconnexion",
                    ]
                ),
            ],
            trash: WordList(parts: ["corbeille"]),
            changes: [
                .defaultApp: WordList(words: ["par défaut", "par defaut"]),
                .permission: WordList(words: ["autoriser", "permettre", "accorder"]),
                // "Download the installer" is English.
                .install: WordList(first: ["installer"], words: ["et installer", "tout installer"]),
            ],
            asksForChange: [
                .defaultApp: WordList(words: ["par défaut", "par defaut"]),
                .permission: WordList(words: [
                    "autoriser", "autorise", "autorisez", "permettre", "permets", "permettez", "accorder", "accorde", "accordez",
                    "accepter", "accepte", "acceptez", "approuver", "approuve", "autorisation", "autorisations", "accès", "acces",
                ]),
                .install: WordList(words: [
                    "installer", "installe", "installez", "réinstaller", "reinstaller", "réinstalle", "reinstalle",
                    "mettre à jour", "mettre a jour", "mets à jour", "mets a jour", "mise à jour", "mise a jour", "mises à jour",
                ]),
            ],
            // "Ne pas autoriser", "Plus tard" (Not Now).
            refuses: WordList(
                first: ["ne", "non", "jamais", "refuser", "interdire"],
                words: ["plus tard", "pas maintenant"]
            ),
            useApp: UseApp(before: ["utiliser"], asked: WordList(words: ["utiliser", "utilise", "utilisez"])),
            dialogRisks: WordList(words: [
                "supprimer", "supprime", "supprimé", "supprimée", "supprimés", "supprimées", "supprimera", "suppression",
                "effacer", "efface", "effacé", "effacée", "effacés", "effacées", "effacera", "effacement", "éliminer", "éliminera",
                "corbeille", "désinstaller", "abandonner", "écraser", "écrasé", "écrasée", "écrasés", "écrasées",
                "remplacer", "remplacé", "remplacée", "remplacés", "remplacées", "remplacera", "réinitialiser", "réinitialisé", "réinitialisés",
                "définitivement", "définitif", "définitive", "permanente", "irréversible", "irréversibles",
                "impossible d annuler", "ne pouvez pas annuler", "ne pourrez pas annuler", "ne peut pas être annulé",
                "ne peut pas être annulée", "ne peut être annulée", "ne pourra pas être annulée",
                "perdre", "perdrez", "perdu", "perdue", "perdus", "perdues",
                "envoyer", "payer", "paiement", "acheter", "achat", "virement", "publier", "soumettre", "résilier",
                "fermer la session", "déconnecter", "déconnexion", "éteindre", "redémarrer",
            ]),
            // Not every "annuler": "Annuler l'abonnement" is what such a dialog
            // is about, and "Annuler les modifications" loses them.
            backsOut: WordList(
                exact: [
                    "annuler", "fermer", "retour", "plus tard", "pas maintenant", "aide", "passer", "en savoir plus", "plus d infos",
                ],
                first: ["non", "ne", "jamais", "conserver", "garder", "enregistrer", "sauvegarder", "afficher"]
            ),
            losesWork: WordList(exact: [
                "ne pas enregistrer", "ne pas enregistrer les modifications", "ne pas sauvegarder", "ne pas conserver",
                "annuler les modifications", "éliminer les modifications", "ignorer les modifications", "abandonner les modifications",
            ]),
            secretFields: WordList(words: [
                "mot de passe", "code d accès", "code d acces", "code secret", "code confidentiel",
            ]),
            // "Messages" is called the same.
            chatOrMailApps: WordList(parts: ["courrier", "messagerie"]),
            terminalApps: WordList(parts: ["terminal"])
        )
    )

    /// "Arrête", "non, attends", "annule ça, s'il te plaît". Only the whole
    /// phrase: "arrête la musique" and "annule l'envoi" ask for something.
    private static let frenchStops: Set<String> = {
        let orders = [
            "stop", "arrête", "arrete", "arrêtez", "arretez", "annule", "annulez", "attends", "attendez",
            "laisse tomber", "laissez tomber", "oublie", "oubliez",
        ]
        let polite = ["", " stp", " s il te plaît", " s il te plait", " s il vous plaît", " s il vous plait"]
        let after = ["", " ça", " ca", " tout", " maintenant", " tout de suite"].flatMap { what in polite.map { what + $0 } }
        let said = ["", "non "].flatMap { before in
            orders.flatMap { order in after.map { before + order + $0 } }
        }
        let others = [
            "arrêter", "arreter", "annuler", "ça suffit", "ca suffit", "un instant", "un moment", "une seconde",
            "attends un instant", "attends un moment", "attends une seconde", "attendez un instant",
            "peu importe", "tant pis",
        ]
        return Set((said + others).map(AppIndex.joined))
    }()
}
