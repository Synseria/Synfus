import ApplicationServices

/// Une fenêtre de client Dofus, c'est-à-dire un perso connecté.
struct DofusClient: Identifiable, Hashable, Sendable {
    let pid: pid_t
    let slotKey: String
    /// Poignée de la fenêtre — ou de l'application pour un dormant. Traverse
    /// la frontière de l'acteur d'inventaire, d'où `AXHandle`.
    let axWindow: AXHandle
    let rawTitle: String
    let name: String
    /// Classe du perso, lue dans le titre de la fenêtre
    /// (« Syl-Ami - Feca - 3.6.7.7 - Release » → « Feca »).
    let characterClass: String?
    /// Perso connu de mémoire, dont l'Accessibilité ne rend plus la fenêtre —
    /// en pratique, un client dans un espace plein écran qui n'est pas actif.
    /// Il reste cliquable : la bascule active le processus puis met sa fenêtre
    /// devant par l'Accessibilité (`FenetreAutreEspace`), ce qui affiche son espace.
    let dormant: Bool
    /// Fenêtre en plein écran (`AXFullScreen`), lue par l'inventaire dans le
    /// même IPC que le titre : sans barre de titre, le contenu commence en
    /// haut de la fenêtre — c'est ce qui place les zones de lecture de l'écran.
    var pleinEcran = false

    var id: String { slotKey }

    /// Le même perso, tel qu'on se le rappelle une fois sa fenêtre hors de vue.
    func remembered() -> DofusClient {
        DofusClient(
            pid: pid, slotKey: slotKey, axWindow: axWindow, rawTitle: rawTitle,
            name: name, characterClass: characterClass, dormant: true, pleinEcran: pleinEcran
        )
    }

    static func == (lhs: DofusClient, rhs: DofusClient) -> Bool {
        lhs.slotKey == rhs.slotKey && lhs.name == rhs.name && lhs.dormant == rhs.dormant
            && lhs.pleinEcran == rhs.pleinEcran
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(slotKey)
    }
}
